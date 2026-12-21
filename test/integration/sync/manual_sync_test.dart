import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';

/// 首页下拉刷新触发的手动双向同步（manualSyncNow）
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppController makeController(Map<String, dynamic> stateJson) {
    final c = AppController();
    c.replaceState(IcostState.fromJson(stateJson));
    return c;
  }

  test('未开启任何云同步通道时返回 null（引导用户去开启）', () async {
    final c = makeController(<String, dynamic>{
      'accounts': <Map<String, dynamic>>[],
      'records': <Map<String, dynamic>>[],
      'settings': <String, dynamic>{},
    });
    expect(c.autoSyncEnabled, false);
    expect(c.webdavAutoSyncEnabled, false);
    final msg = await c.manualSyncNow();
    expect(msg, isNull, reason: '两条通道都没开，应返回 null 让 UI 提示去开启');
  });

  test('配置不完整的 WebDAV（有地址无密码）不视为已开启', () async {
    final c = makeController(<String, dynamic>{
      'accounts': <Map<String, dynamic>>[],
      'records': <Map<String, dynamic>>[],
      'settings': <String, dynamic>{
        'webdav': <String, dynamic>{
          'autoSync': true,
          'url': 'https://dav.example.com',
          'user': 'u',
        },
      },
    });
    expect(c.webdavAutoSyncEnabled, false);
    expect(await c.manualSyncNow(), isNull);
  });
}
