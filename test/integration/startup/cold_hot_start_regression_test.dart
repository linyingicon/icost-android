import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/app/lifecycle/app_lifecycle_manager.dart';
import 'package:youshu_app/core/database/database_manager.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

/// 任务 01：冷启动 / 热启动回归测试。
///
/// 冷启动覆盖：load() 完成后 store 与启动阶段就绪、正常加载不写异常横幅、
/// 看门狗/重复 load 不得覆盖已加载的真实数据。
/// 热启动覆盖：切后台落盘 + 双通道同步、回前台补记 / 锁屏 / 通知重排 /
/// 版本检查，且离开时间取最早的 inactive/hidden 时刻。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('youshu-boot-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => dir.path,
    );
  });
  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  group('01 冷启动回归', () {
    test('load 完成后首页就绪、正常加载不误报异常，看门狗不覆盖已加载数据', () async {
      final c = AppController();
      addTearDown(c.dispose);

      await c.load();

      expect(c.store, isNotNull, reason: '冷启动结束必须装配可用 store');
      expect(c.bootState.isReady, isTrue, reason: '首屏就绪阶段必须成功');
      expect(c.bootState.hasFailure, isFalse, reason: '正常冷启动不应有失败阶段');
      expect(c.readOnly, isFalse, reason: '正常加载不应进入只读保护');
      final note = c.loadNote;
      expect(
        note == null || note.contains('首次启动') || note.contains('已避免覆盖备份'),
        isTrue,
        reason: '正常加载不得把统计信息写成异常横幅:$note',
      );

      final loaded = c.store!;
      final recordCount = loaded.state.records.length;
      final accountCount = loaded.state.accounts.length;

      // 加载完成后看门狗/逃生按钮再次触发，不得替换已就绪的真实数据。
      c.forceBootReady();

      expect(identical(c.store, loaded), isTrue, reason: '看门狗不得重建已就绪 store');
      expect(c.store!.state.records.length, recordCount);
      expect(c.store!.state.accounts.length, accountCount);
      expect(c.readOnly, isFalse);
    });

    test('已有数据被 replaceState 装配后，看门狗不会把它清空或写成只读', () {
      final c = AppController();
      addTearDown(c.dispose);

      final state = IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '默认账本',
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
        'accounts': [
          {
            'id': 'a1',
            'name': '工资卡',
            'type': 'fund',
            'currency': 'CNY',
            'balance': 1200,
          }
        ],
        'records': [
          {
            'id': 'r1',
            'type': 'expense',
            'amount': 42,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-12-20T09:00',
          }
        ],
        'categories': [
          {'id': 'food', 'name': '餐饮'}
        ],
        'settings': <String, dynamic>{},
      });
      c.replaceState(state);
      final ready = c.store!;

      c.forceBootReady();

      expect(identical(c.store, ready), isTrue);
      expect(c.readOnly, isFalse);
      expect(c.store!.state.records.single.id, 'r1');
      expect(c.store!.state.accounts.single.balance, 1200);
    });
  });

  group('01 热启动回归', () {
    test('切后台落盘并双通道同步；回前台补记、锁屏、通知重排、版本检查均执行', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      _enableLock(c);
      c.flushes = 0;
      c.cloudSyncs = 0;
      c.webdavSyncs = 0;
      var now = DateTime(2026, 12, 20, 10, 0);
      var locks = 0;
      var checks = 0;
      var resumed = 0;
      final mgr = _manager(c,
          now: () => now,
          onLock: () => locks++,
          onCheck: () => checks++,
          onResumed: () => resumed++);

      mgr.handle(AppLifecycleState.paused);
      expect(c.flushes, 1, reason: '切后台必须立即落盘');
      expect(c.cloudSyncs, 1, reason: '切后台必须补一次云端同步');
      expect(c.webdavSyncs, 1, reason: '切后台必须补一次 WebDAV 同步');

      now = now.add(const Duration(seconds: 61));
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(locks, 1, reason: '超过锁屏阈值且已设密码，必须重新解锁');
      expect(c.resumes, 1, reason: '回前台必须触发跨天/跨月补记');
      expect(resumed, 1, reason: '回前台必须重排已排通知（F14）');
      expect(checks, 1, reason: '回前台必须执行安装版本检查');
      expect(c.notifications, greaterThanOrEqualTo(1));

      // 再次 resumed 且期间没有离开前台：不应重复锁屏。
      mgr.handle(AppLifecycleState.resumed);
      await _settle();
      expect(locks, 1);
      expect(c.resumes, 2);
      expect(resumed, 2);
      expect(checks, 2);
    });

    test('离开时长取最早的 inactive 时刻，后续 paused 不覆盖', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      _enableLock(c);
      c.flushes = 0;
      c.cloudSyncs = 0;
      c.webdavSyncs = 0;
      var now = DateTime(2026, 12, 20, 10, 0);
      var locks = 0;
      final mgr = _manager(c,
          now: () => now,
          onLock: () => locks++,
          onCheck: () {},
          onResumed: () {});

      mgr.handle(AppLifecycleState.inactive);
      now = now.add(const Duration(seconds: 30));
      mgr.handle(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 31)); // 距 inactive 已 61 秒
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(locks, 1, reason: '应按最早离开前台时刻判定锁屏');
    });

    test('短时间切后台回前台不锁屏，但补记/重排/版本检查照常执行', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      _enableLock(c);
      c.flushes = 0;
      c.cloudSyncs = 0;
      c.webdavSyncs = 0;
      var now = DateTime(2026, 12, 20, 10, 0);
      var locks = 0;
      var checks = 0;
      var resumed = 0;
      final mgr = _manager(c,
          now: () => now,
          onLock: () => locks++,
          onCheck: () => checks++,
          onResumed: () => resumed++);

      mgr.handle(AppLifecycleState.hidden);
      now = now.add(const Duration(seconds: 10));
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(locks, 0, reason: '未达阈值不应锁屏');
      expect(c.resumes, 1);
      expect(resumed, 1);
      expect(checks, 1);
    });

    test('热启动只刷新界面，不重建 store，也不清空用户数据', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      c.replaceState(IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '默认账本',
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
        'records': [
          {
            'id': 'hot-r1',
            'type': 'expense',
            'amount': 9.9,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-12-20T09:00',
          }
        ],
        'settings': <String, dynamic>{},
      }));
      final ready = c.store!;
      var now = DateTime(2026, 12, 20, 10, 0);
      final mgr = _manager(c,
          now: () => now, onLock: () {}, onCheck: () {}, onResumed: () {});

      mgr.handle(AppLifecycleState.paused);
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(identical(c.store, ready), isTrue);
      expect(c.store!.state.records.single.id, 'hot-r1');
      expect(c.readOnly, isFalse);
    });

    test('detached 立即落盘并双通道同步，且按最早离开时刻判定锁屏', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      _enableLock(c);
      c.flushes = 0;
      c.cloudSyncs = 0;
      c.webdavSyncs = 0;
      var now = DateTime(2026, 12, 20, 10, 0);
      var locks = 0;
      var checks = 0;
      var resumed = 0;
      final mgr = _manager(c,
          now: () => now,
          onLock: () => locks++,
          onCheck: () => checks++,
          onResumed: () => resumed++);

      // detached 与 paused 等价：立即落盘 + 双通道同步，并记录离开时刻。
      mgr.handle(AppLifecycleState.detached);
      expect(c.flushes, 1, reason: 'detached 必须立即落盘');
      expect(c.cloudSyncs, 1, reason: 'detached 必须补一次云端同步');
      expect(c.webdavSyncs, 1, reason: 'detached 必须补一次 WebDAV 同步');

      now = now.add(const Duration(seconds: 30));
      // detached 之后又来 paused：离开时刻不得被覆盖（取最早的 detached）。
      mgr.handle(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 31)); // 距 detached 已 61 秒
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(locks, 1, reason: '应按最早 detached 时刻判定锁屏');
      expect(c.resumes, 1);
      expect(resumed, 1);
      expect(checks, 1);
    });

    test('未设密码时长时间离开不锁屏，但补记/重排/版本检查照常执行', () async {
      final c = _SpyController();
      addTearDown(c.dispose);
      // 装配有数据但未设置密码的状态。
      c.replaceState(IcostState.fromJson(<String, dynamic>{
        'version': 1,
        'ledger': '默认账本',
        'ledgers': [
          {'id': 'default', 'name': '默认账本'}
        ],
        'records': [
          {
            'id': 'nopwd-r1',
            'type': 'expense',
            'amount': 5,
            'currency': 'CNY',
            'catId': 'food',
            'date': '2026-12-20T09:00',
          }
        ],
        'settings': <String, dynamic>{},
      }));
      expect(c.state!.settings.passwordOn, isFalse, reason: '前置：未设密码');
      c.flushes = 0;
      var now = DateTime(2026, 12, 20, 10, 0);
      var locks = 0;
      var checks = 0;
      var resumed = 0;
      final mgr = _manager(c,
          now: () => now,
          onLock: () => locks++,
          onCheck: () => checks++,
          onResumed: () => resumed++);

      mgr.handle(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 120));
      mgr.handle(AppLifecycleState.resumed);
      await _settle();

      expect(locks, 0, reason: '未设密码即使长时间离开也不得锁屏');
      expect(c.resumes, 1, reason: '补记仍照常执行');
      expect(resumed, 1, reason: '通知重排仍照常执行');
      expect(checks, 1, reason: '版本检查仍照常执行');
    });

    test('commit 产生脏版本后 detached 真实落盘，重载后数据存在', () async {
      // 用真实 controller（不覆盖 flush），确保 detached 走真实落盘链路。
      final c = AppController();
      addTearDown(c.dispose);
      await c.load();
      final dbPath = '${dir.path}/youshu.db';
      final keyPath = '${dir.path}/icost_data.key';
      final legacy = '${dir.path}/icost_state.json';

      // 在内存里追加一条记录并 commit：commit 只调度 postFrame 延后落盘，
      // 此刻磁盘尚未写入，这正是「未 flush 的脏版本」。
      c.state!.raw.putIfAbsent('records', () => <dynamic>[]);
      (c.state!.raw['records'] as List).add(<String, dynamic>{
        'id': 'dirty-r1',
        'type': 'expense',
        'amount': 66.6,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'a1',
        'date': '2026-12-21T10:00',
        'note': 'detached-flush',
      });
      c.commit();

      // detached 触发 controller.flush() 真实落盘（handle 内部 unawaited）。
      final mgr = AppLifecycleManager(
        controller: c,
        now: () => DateTime(2026, 12, 21, 12, 0),
        onLockRequired: () {},
        onCheckInstalledVersion: () async {},
      );
      mgr.handle(AppLifecycleState.detached);
      // handle 里是 unawaited(flush)，这里再 await 一次（单飞复用同一落盘任务）。
      await c.flush();

      // 用全新 store 从相同路径重载，验证脏版本确实写到了磁盘。
      final reopened =
          SqliteStateStore(dbPath, legacyPath: legacy, keyPath: keyPath);
      final result = await reopened.loadAsync();
      expect(result.status, LoadStatus.ok, reason: '重载应成功: ${result.error}');
      expect(result.state, isNotNull);
      expect(result.state!.records.any((r) => r.id == 'dirty-r1'), isTrue,
          reason: 'detached 落盘后，重载必须看到 commit 产生的脏版本');
      expect(result.state!.records.firstWhere((r) => r.id == 'dirty-r1').note,
          'detached-flush');
      await reopened.waitForWrites();
    });
  });
}

class _SpyController extends AppController {
  int flushes = 0;
  int resumes = 0;
  int cloudSyncs = 0;
  int webdavSyncs = 0;
  int notifications = 0;

  @override
  Future<void> flush() async {
    flushes++;
  }

  @override
  Future<void> autoSyncNow({bool force = false, List<String>? log}) async {
    cloudSyncs++;
  }

  @override
  Future<void> webdavAutoSyncNow(
      {bool force = false, List<String>? log}) async {
    webdavSyncs++;
  }

  @override
  void resume() {
    resumes++;
    super.resume();
  }

  @override
  void notifyListeners() {
    notifications++;
    super.notifyListeners();
  }
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

AppLifecycleManager _manager(
  _SpyController c, {
  required DateTime Function() now,
  required void Function() onLock,
  required void Function() onCheck,
  required void Function() onResumed,
}) =>
    AppLifecycleManager(
      controller: c,
      now: now,
      lockThreshold: const Duration(seconds: 60),
      onLockRequired: onLock,
      onCheckInstalledVersion: () async {
        onCheck();
      },
      onResumed: () async {
        onResumed();
      },
    );

void _enableLock(_SpyController c) {
  if (c.state == null) {
    c.replaceState(IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'ledgers': [
        {'id': 'default', 'name': '默认账本'}
      ],
      'settings': <String, dynamic>{},
    }));
  }
  c.state!.settings.raw['password'] = true;
  c.state!.settings.raw['pin'] = '1234';
}
