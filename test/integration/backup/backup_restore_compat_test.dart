import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/backup/restore_service.dart';
import 'package:youshu_app/data/migrations/migration_controller.dart';
import 'package:youshu_app/data/migrations/schema.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 任务 10：备份恢复兼容检查。
///
/// 已有测试覆盖历史版本备份字段不丢、加密/明文导入、篡改拒绝。本文件补齐
/// 兼容机制协同：旧版本备份解析 → 版本校验 → 恢复后规则口径补齐（幂等），
/// 以及高版本拒绝、结构缺失拒绝、未知字段保留。

Map<String, dynamic> _oldBackup({int schemaVersion = 1}) => <String, dynamic>{
      'version': 1,
      'modelSchemaVersion': schemaVersion,
      'ledger': '旧账本',
      'records': <dynamic>[
        <String, dynamic>{
          'id': 'old-r',
          'type': 'expense',
          'amount': 9.9,
          'date': '2024-05-01',
          'note': '旧备份流水',
        }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '旧卡',
          'type': 'fund',
          'balance': 60,
        }
      ],
      'categories': <dynamic>[],
      'unknownFutureField': {'keep': true},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('旧版本备份解析后字段不丢，未知字段保留', () {
    final parsed =
        BackupValidator.decodeValidatedPayload(jsonEncode(_oldBackup()));
    expect(parsed, isNotNull);
    expect(parsed!.records.single.amount, 9.9);
    expect(parsed.raw['unknownFutureField'], {'keep': true});
  });

  test('版本校验：低版本/同版本接受，高版本拒绝，结构缺失拒绝', () {
    final low = BackupValidator.decodeValidatedPayload(
        jsonEncode(_oldBackup(schemaVersion: 1)))!;
    expect(
      RestoreService.validateParsed(low,
          isValidShape: BackupValidator.isValidStateShape),
      isNull,
      reason: '低版本备份应可恢复（恢复后由规则口径补齐）',
    );

    final same = BackupValidator.decodeValidatedPayload(
        jsonEncode(_oldBackup(schemaVersion: kModelSchemaVersion)))!;
    expect(
      RestoreService.validateParsed(same,
          isValidShape: BackupValidator.isValidStateShape),
      isNull,
    );

    final high = BackupValidator.decodeValidatedPayload(
        jsonEncode(_oldBackup(schemaVersion: kModelSchemaVersion + 1)))!;
    expect(
      RestoreService.validateParsed(high,
          isValidShape: BackupValidator.isValidStateShape),
      contains('高于当前应用支持的版本'),
    );

    // 结构缺失：records 不是数组 → 解析阶段就拒绝。
    final broken = BackupValidator.decodeValidatedPayload(
        jsonEncode(<String, dynamic>{'version': 1, 'records': 'not-a-list'}));
    expect(broken, isNull);
  });

  test('恢复后规则口径补齐：低版本备份经 syncRulesToCurrent 补齐并幂等', () {
    final parsed =
        BackupValidator.decodeValidatedPayload(jsonEncode(_oldBackup()))!;
    final store = Store(parsed);
    late final MigrationController migrations;
    var saved = 0;
    migrations = MigrationController(
      storeOf: () => store,
      readOnlyOf: () => false,
      saveNow: (_) => saved++,
    );

    // 旧备份缺 ruleSchemaVersion → syncRulesToCurrent 补齐。
    expect(parsed.raw.containsKey('ruleSchemaVersion'), isFalse);
    migrations.syncRulesToCurrent(parsed);
    expect(parsed.raw['ruleSchemaVersion'], kRuleSchemaVersionConst);
    expect(saved, greaterThanOrEqualTo(0));

    // 再次执行幂等：标记不再变化。
    final markBefore = parsed.raw['ruleSchemaVersion'];
    final recordsBefore = parsed.records.length;
    migrations.syncRulesToCurrent(parsed);
    expect(parsed.raw['ruleSchemaVersion'], markBefore);
    expect(parsed.records.length, recordsBefore, reason: '补齐不得重复生成账单');
    expect(parsed.raw['unknownFutureField'], {'keep': true}, reason: '未知字段不丢');
  });

  test('无 modelSchemaVersion 的更早备份：恢复后补齐标记，重复补齐幂等', () {
    // 更老版本完全没有 modelSchemaVersion / ruleSchemaVersion 字段。
    final raw = _oldBackup();
    raw.remove('modelSchemaVersion');
    final parsed = BackupValidator.decodeValidatedPayload(jsonEncode(raw))!;
    expect(parsed.raw.containsKey('modelSchemaVersion'), isFalse);

    final store = Store(parsed);
    final migrations = MigrationController(
      storeOf: () => store,
      readOnlyOf: () => false,
      saveNow: (_) {},
    );

    migrations.ensureModelSchema(parsed);
    final schemaAfter = parsed.raw['modelSchemaVersion'];
    expect(schemaAfter, isNotNull, reason: '恢复后应补齐模型版本标记');
    // 记录与未知字段不因补齐而丢失。
    expect(parsed.records.length, 1);
    expect(parsed.raw['unknownFutureField'], {'keep': true});

    // 再次补齐幂等：标记不再变化、记录不重复。
    migrations.ensureModelSchema(parsed);
    expect(parsed.raw['modelSchemaVersion'], schemaAfter);
    expect(parsed.records.length, 1);
  });

  test('明文备份与解析结果均可还原业务数据（恢复入口可用）', () {
    final text = jsonEncode(_oldBackup());
    final parsed = BackupValidator.decodeValidatedPayload(text)!;
    expect(parsed.records.single.note, '旧备份流水');
    expect(parsed.accounts.single.name, '旧卡');
    // 解析出的状态可重新编码为等价 JSON（导出/再备份兼容）。
    final reEncoded = jsonEncode(parsed.toJson());
    final reparsed = BackupValidator.decodeValidatedPayload(reEncoded);
    expect(reparsed, isNotNull);
    expect(reparsed!.records.single.amount, 9.9);
    expect(reparsed.raw['unknownFutureField'], {'keep': true});
  });
}
