import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/database/database_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('首屏加载看门狗', () {
    test('forceBootReady 在 store 为空时装配只读空状态', () {
      final c = AppController();
      expect(c.store, isNull);

      c.forceBootReady();

      expect(c.store, isNotNull, reason: '看门狗必须让 store 就绪以离开转圈页');
      expect(c.state, isA<IcostState>());
      expect(c.readOnly, isTrue, reason: '兜底状态必须只读，绝不覆盖原数据');
      expect(c.loadNote, contains('超时'));
    });

    test('forceBootReady 自身即通知，不依赖调用方（防转圈页不刷新）', () {
      final src = File('lib/app/app_controller.dart').readAsStringSync();
      final start = src.indexOf('void forceBootReady()');
      expect(start, greaterThanOrEqualTo(0));
      // 截取整个方法体（到下一个方法定义），方法较长，早先只截 500 字符会漏掉末尾的通知。
      final rest = src.substring(start);
      final nextMethod = rest.indexOf('\n  void ', 1);
      final body = nextMethod > 0 ? rest.substring(0, nextMethod) : rest;
      expect(body, contains('notifyListeners()'),
          reason: '兜底装配 store 后必须自己通知一次，确保界面离开转圈页');
    });

    test('顶层重建签名含 store 就绪位与 4 秒 UI 看门狗', () {
      final app = File('lib/app/app.dart').readAsStringSync();
      final config = File('lib/app/config/app_config.dart').readAsStringSync();
      expect(app, contains("controller.store == null ? 'boot' : 'ready'"),
          reason: 'store 就绪必须纳入顶层签名，确保时序边界下顶层重建');
      expect(config, contains('Duration(seconds: 4)'),
          reason: 'UI 看门狗应尽快兜底，缩短转圈体感');
    });

    test('forceBootReady 不覆盖已就绪的正常 store', () {
      final c = AppController();
      c.forceBootReady();
      final first = c.store;
      final firstNote = c.loadNote;
      // 再次调用不应改变已就绪状态（正常 load 随后返回时不受干扰）
      c.forceBootReady();
      expect(identical(c.store, first), isTrue);
      expect(c.loadNote, firstNote);
    });

    test('SQLite 主 payload 可在后台解析，避免启动阻塞主线程', () async {
      final text = File('assets/sample_state.json').readAsStringSync();
      final st = await parseStatePayloadInBackground(text);
      expect(st, isNotNull, reason: '后台解析必须与主线程解析结果一致');
      expect(st!.records, isNotEmpty);
    });

    test('正常状态可替换兜底状态', () {
      final c = AppController();
      c.forceBootReady();
      expect(c.readOnly, isTrue);

      // 模拟 load 随后成功返回，replaceState 会解除只读并装配真实数据
      final real = IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '默认账本',
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
      });
      c.replaceState(real);
      expect(c.readOnly, isFalse);
      expect(c.state!.ledger, '默认账本');
    });
  });
}
