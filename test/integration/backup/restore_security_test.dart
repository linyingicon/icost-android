import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

Map<String, dynamic> _state(String updatedAt, {bool lock = false}) => {
      'ledger': '默认账本',
      'accounts': [
        {
          'id': 'a1',
          'name': 'A',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 1
        },
      ],
      'records': [],
      'categories': [],
      'tags': [],
      'syncMeta': {'updatedAt': updatedAt},
      'settings': {
        'pin': lock ? '1234' : '',
        'password': lock,
        'faceId': lock,
      },
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('恢复整包时保留本机锁屏', () {
    test('云端覆盖不清掉 pin / password / faceId', () async {
      final c = AppController();
      c.replaceState(
          IcostState.fromJson(_state('2026-12-01T00:00:00.000Z', lock: true)));
      expect(c.state!.settings.passwordOn, isTrue);
      expect(c.state!.settings.pin, '1234');

      // 备份包按设计清空了锁屏字段
      final remoteText = Exporter.json(
          IcostState.fromJson(_state('2026-12-02T00:00:00.000Z', lock: true)));
      final pulled = await c.applyRemoteIfNewer(remoteText, channel: 'test');
      expect(pulled, isTrue);
      expect(c.state!.settings.passwordOn, isTrue, reason: '恢复后应用锁必须仍然有效');
      expect(c.state!.settings.pin, '1234');
      expect(c.state!.settings.faceId, isTrue);
    });

    test('不带 keepSecurity 时按整包替换（默认行为不变）', () {
      final c = AppController();
      c.replaceState(
          IcostState.fromJson(_state('2026-12-01T00:00:00.000Z', lock: true)));
      c.replaceState(IcostState.fromJson(_state('2026-12-02T00:00:00.000Z')));
      expect(c.state!.settings.passwordOn, isFalse);
    });

    test('securitySnapshot / applySecurity 往返一致', () {
      final s = Store(
          IcostState.fromJson(_state('2026-12-01T00:00:00.000Z', lock: true)));
      final snap = s.securitySnapshot();
      final target =
          Store(IcostState.fromJson(_state('2026-12-01T00:00:00.000Z')));
      target.applySecurity(snap);
      expect(target.state.settings.passwordOn, isTrue);
      expect(target.state.settings.pin, '1234');
      expect(target.state.settings.faceId, isTrue);
    });
  });
}
