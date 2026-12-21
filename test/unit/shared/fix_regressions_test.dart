import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/check_update.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

IcostState _empty() => IcostState.fromJson({
      'ledger': '默认账本',
      'ledgers': [
        {'name': '默认账本', 'currency': 'CNY'}
      ],
      'accounts': [],
      'records': [],
      'categories': [],
      'tags': [],
      'settings': {},
    });

Map<String, dynamic> _rec(String id, String date, num amount,
        {String type = 'expense'}) =>
    {
      'id': id,
      'type': type,
      'amount': amount,
      'currency': 'CNY',
      'catId': 'c1',
      'accountId': 'a1',
      'date': date,
      'ledger': '默认账本',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('同步冲突（上次同步后两边都改过）', () {
    test('版本时间按绝对时刻比较：本机带 +08:00 偏移时不再误判', () async {
      final c = AppController()..replaceState(_empty());
      // 本机：2026-12-01 00:00 +08:00 == 2025-11-30T16:00Z
      c.store!.state.setSyncUpdatedAt('2026-12-01T00:00:00+08:00');
      final remote = jsonDecode(c.exportJsonText()) as Map<String, dynamic>;
      // 云端：2026-11-30T20:00Z，比本机晚 4 小时（旧代码按字典序会认为本机更新）
      remote['syncMeta'] = {'updatedAt': '2026-11-30T20:00:00.000Z'};
      final pulled =
          await c.applyRemoteIfNewer(jsonEncode(remote), channel: 'cloud');
      expect(pulled, isTrue, reason: '云端实际更新，应覆盖本机');
      expect(c.store!.state.syncUpdatedAt, '2026-11-30T20:00:00.000Z');
    });

    test('两边都改过 → 判冲突：不覆盖本机，标志位为真', () async {
      final c = AppController()..replaceState(_empty());
      c.store!.setCloudBase({'lastAt': '2026-12-05 00:00'});
      c.store!.state.setSyncUpdatedAt('2026-12-06T00:00:00.000Z');
      final remote = jsonDecode(c.exportJsonText()) as Map<String, dynamic>;
      remote['syncMeta'] = {'updatedAt': '2026-12-08T00:00:00.000Z'};
      final pulled =
          await c.applyRemoteIfNewer(jsonEncode(remote), channel: 'cloud');
      expect(pulled, isFalse);
      expect(c.lastSyncConflict, isTrue);
      expect(c.store!.state.syncUpdatedAt, '2026-12-06T00:00:00.000Z',
          reason: '冲突时本机数据必须保持不变');
    });

    test('上次同步后本机没改 → 云端可以覆盖，不算冲突', () async {
      final c = AppController()..replaceState(_empty());
      c.store!.setCloudBase({'lastAt': '2026-12-07 00:00'});
      c.store!.state.setSyncUpdatedAt('2026-12-06T00:00:00.000Z');
      final remote = jsonDecode(c.exportJsonText()) as Map<String, dynamic>;
      remote['syncMeta'] = {'updatedAt': '2026-12-08T00:00:00.000Z'};
      final pulled =
          await c.applyRemoteIfNewer(jsonEncode(remote), channel: 'cloud');
      expect(pulled, isTrue);
      expect(c.lastSyncConflict, isFalse);
    });
  });

  group('启动更新提醒（云端关闭时不该天天弹）', () {
    CheckUpdateService svc({bool required = false, int code = 90}) =>
        CheckUpdateService(
          client: MockClient((req) async => http.Response(
                jsonEncode({
                  'versionCode': code,
                  'versionName': '2.0.${code}',
                  'url': 'https://x.test/app.apk',
                  'size': 100,
                  'notes': 'n',
                  'required': required,
                }),
                200,
              )),
        );

    test('云端通道关闭时默认不自动检查，不会弹更新', () async {
      final c = AppController()..replaceState(_empty());
      updatePromptTick.value = null;
      expect(c.autoCheckUpdateEnabled, isFalse, reason: '默认跟随云端开关');
      await c.checkUpdateOncePerDay(
          service: svc(), localCode: 10, today: '2026-12-09');
      expect(updatePromptTick.value, isNull);
    });

    test('手动打开开关后会提示；点「稍后」后同版本不再提示', () async {
      final c = AppController()..replaceState(_empty());
      c.setAutoCheckUpdate(true);
      updatePromptTick.value = null;
      final s = svc();
      await c.checkUpdateOncePerDay(
          service: s, localCode: 10, today: '2026-12-09');
      expect(updatePromptTick.value?.versionCode, 90);

      // 用户点了稍后
      c.skipUpdateVersion(90);
      updatePromptTick.value = null;
      await c.checkUpdateOncePerDay(
          service: s, localCode: 10, today: '2026-12-10');
      expect(updatePromptTick.value, isNull, reason: '同版本不再打扰');
      s.close();
    });

    test('强制更新不受「稍后」影响，仍然提示', () async {
      final c = AppController()..replaceState(_empty());
      c.setAutoCheckUpdate(true);
      c.skipUpdateVersion(90);
      updatePromptTick.value = null;
      final s = svc(required: true);
      await c.checkUpdateOncePerDay(
          service: s, localCode: 10, today: '2026-12-11');
      expect(updatePromptTick.value?.versionCode, 90);
      s.close();
    });
  });

  group('统计口径与共用工具', () {
    test('summaryOf 与 summary(statRecords) 完全等价', () {
      final raw = {
        ..._empty().raw,
        'records': [
          _rec('r1', '2026-12-01', 10),
          {..._rec('r2', '2026-12-02', 5), 'excludeFromStats': true},
          {..._rec('r3', '2026-12-03', 3), 'type': 'income'},
        ],
      };
      final s = Store(IcostState.fromJson(raw));
      final list = s.state.records;
      expect(s.summaryOf(list).expense, s.summary(s.statRecords(list)).expense);
      expect(s.summaryOf(list).expense, 10);
    });

    test('monthlyNetFlow：空月份按 0 计入分母，不再只平均活跃月', () {
      final raw = {
        ..._empty().raw,
        'records': [
          _rec('r1', '2026-10-05', 100, type: 'income'),
        ],
      };
      final s = Store(IcostState.fromJson(raw));
      // 近 2 个月：2026-11 无记录、2026-10 有 100 收入
      final avg = s.monthlyNetFlow(2, DateTime(2026, 12, 9));
      expect(avg, 50);
    });

    test('AA 自定义份额：他人份额超本金时不把「我」算成负数，合计仍等于本金', () {
      final s = Store(_empty());
      final plan = s.aaPreview(100, 0, 0, {
        'people': 2,
        'mode': 'custom',
        'shares': [0, 150],
        'names': ['好友A'],
      });
      final shares = plan['shares'] as List<double>;
      expect(shares[0], 0, reason: '「我」的份额不能为负');
      expect(shares[0] + shares[1], 100, reason: '分摊合计必须等于本金');
    });

    test('数据体检能查出「旧账单缺币种」', () {
      final raw = {
        ..._empty().raw,
        'records': [
          {..._rec('r1', '2026-12-01', 10), 'currency': ''},
        ],
      };
      final s = Store(IcostState.fromJson(raw));
      expect(s.healthCheck().any((i) => i.key == 'currency'), isTrue);
    });
  });
}
