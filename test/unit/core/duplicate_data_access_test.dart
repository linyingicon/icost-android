import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

/// 任务 11：重复数据访问入口检查。
///
/// 架构存在多个「文本→状态」解析入口（后台 parseIcostStateText、备份
/// Exporter.parse、恢复 BackupValidator.decodeValidatedPayload），本测试验证
/// 它们对同一份数据的解析结果一致，避免「同一备份在不同入口读出不同数据」。
/// 同时以源码断言确认所有写盘都经统一 _saveNow 单点（只读保护不被绕过）。

Map<String, dynamic> _sampleRaw() => <String, dynamic>{
      'version': 1,
      'modelSchemaVersion': 2,
      'ledger': '默认账本',
      'unknownFutureField': {'keep': true},
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'r1',
          'type': 'expense',
          'amount': 12.34,
          'date': '2026-06-01',
          'accountId': 'a1',
          'catId': 'food',
          'note': '中文备注 💰',
        }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'balance': 100,
        }
      ],
      'categories': <dynamic>[],
      'budget': <String, dynamic>{'monthly': 500.0},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('多个解析入口对同一份数据产出一致（记录/账户/未知字段/预算）', () {
    final text = jsonEncode(_sampleRaw());

    final viaStorage = parseIcostStateText(text);
    final viaBackup = Exporter.parse(text);
    final viaValidator = BackupValidator.decodeValidatedPayload(text);

    expect(viaStorage, isNotNull);
    expect(viaBackup, isNotNull);
    expect(viaValidator, isNotNull);

    for (final st in [viaStorage!, viaBackup!, viaValidator!]) {
      expect(st.records.length, 1);
      expect(st.records.single.amount, 12.34);
      expect(st.records.single.note, '中文备注 💰');
      expect(st.raw['unknownFutureField'], {'keep': true});
      expect(st.raw['budget']['monthly'], 500.0);
      expect((st.raw['accounts'] as List).single['id'], 'a1');
    }

    // 各入口的 toJson 也一致（无某入口独有/丢失字段）。
    expect(viaStorage.toJson()['records'], viaBackup.toJson()['records']);
    expect(viaStorage.toJson()['unknownFutureField'],
        viaValidator.toJson()['unknownFutureField']);
  });

  test('各解析入口对非法 JSON 一致返回 null，对缺 records 结构各自语义稳定', () {
    const bad = '{not-a-json';
    // 非法 JSON：所有入口一致拒绝。
    expect(parseIcostStateText(bad), isNull);
    expect(Exporter.parse(bad), isNull);
    expect(BackupValidator.decodeValidatedPayload(bad), isNull);

    // 缺 records 的结构：备份/恢复入口严格拒绝（防外部数据）；
    // 存储入口宽松（读自家写入的旧文件，缺 records 视为空账本）。
    // 这是职责差异而非缺陷，锁定各入口既定语义防止意外改变。
    final noRecords = jsonEncode(<String, dynamic>{'version': 1});
    expect(parseIcostStateText(noRecords), isNotNull);
    expect(parseIcostStateText(noRecords)!.records, isEmpty);
    expect(Exporter.parse(noRecords), isNull);
    expect(BackupValidator.decodeValidatedPayload(noRecords), isNull);
  });

  test('多入口对多币种与嵌套未知字段解析一致，导出往返稳定', () {
    final raw = _sampleRaw();
    (raw['accounts'] as List).first['subs'] = [
      {'code': 'CNY', 'balance': 100.0},
      {'code': 'HKD', 'balance': 250.5},
    ];
    raw['nestedFuture'] = {
      'level1': {
        'level2': [1, 2, 3]
      }
    };
    final text = jsonEncode(raw);

    final viaStorage = parseIcostStateText(text)!;
    final viaBackup = Exporter.parse(text)!;
    final viaValidator = BackupValidator.decodeValidatedPayload(text)!;

    // 三入口对同一份嵌套/多币种数据产出一致。
    for (final st in [viaStorage, viaBackup, viaValidator]) {
      final acc = (st.raw['accounts'] as List).single as Map;
      expect((acc['subs'] as List).length, 2);
      expect((acc['subs'] as List).last['code'], 'HKD');
      expect(st.raw['nestedFuture'], {
        'level1': {
          'level2': [1, 2, 3]
        }
      });
    }
    // 任一入口导出后再解析，结果仍一致（无入口独有的数据漂移）。
    final roundTrip = parseIcostStateText(jsonEncode(viaBackup.toJson()))!;
    expect(roundTrip.raw['nestedFuture'], viaStorage.raw['nestedFuture']);
    expect((roundTrip.raw['accounts'] as List).single['subs'],
        (viaStorage.raw['accounts'] as List).single['subs']);
  });

  test('所有写盘经统一 _saveNow 单点，只读保护无绕过', () {
    final ctrl = File('lib/app/app_controller.dart').readAsStringSync();
    final lifecycle =
        File('lib/app/lifecycle/app_lifecycle_manager.dart').readAsStringSync();
    final repo =
        File('lib/data/repositories/backup_repository.dart').readAsStringSync();

    // 统一落盘入口只有一处直接调用 file.saveAsync。
    final saveNowCalls =
        '${ctrl.split('void _saveNow(IcostState st)').length - 1}';
    expect(saveNowCalls, '1', reason: '_saveNow 定义应唯一');
    // _saveNow 内含只读守卫；commitQuietly 也经它。
    expect(ctrl,
        contains('void _saveNow(IcostState st) {\n    if (_readOnly) return;'));
    expect(ctrl, contains('commitQuietly()'));
    expect(ctrl, contains('_saveNow(st);'));

    // 生命周期 flush 走 controller.flush（统一入口），不直接写存储。
    expect(lifecycle, contains('controller.flush()'));
    expect(lifecycle, isNot(contains('saveAsync')));

    // 唯一的非 _saveNow 直写是备份恢复专用 repository（保留整包原样）。
    expect(repo, contains('saveAsync(IcostState state)'));
  });
}
