import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/datasources/webdav.dart';
import 'package:youshu_app/data/models/models.dart';

IcostState _state(int n, {String note = 'stable'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 's$i',
            'type': 'expense',
            'amount': 1.0 + i,
            'currency': 'CNY',
            'catId': 'food',
            'accountId': 'a1',
            'date': '2026-06-01T10:00',
            'note': '$note-$i',
          }
      ],
      'accounts': <dynamic>[
        <String, dynamic>{
          'id': 'a1',
          'name': '卡',
          'type': 'fund',
          'currency': 'CNY',
          'balance': 100
        }
      ],
      'categories': <dynamic>[],
      'ledgers': <dynamic>[
        <String, dynamic>{'id': 'default', 'name': '默认账本'}
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() async =>
      dir = await Directory.systemTemp.createTemp('youshu-stability-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('异常退出：遗留 .tmp 半截文件不影响主文件读取', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    await store.saveAsync(_state(3, note: 'good'));
    await File('$path.tmp').writeAsString('YSC1:half-written', flush: true);

    final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
    expect(loaded.status, LoadStatus.ok);
    expect(loaded.state!.records.length, 3);
    expect(loaded.state!.records.first.note, 'good-0');
  });

  test('写入中断：主文件被截断时自动回退 .bak，不丢数据', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    await store.saveAsync(_state(2, note: 'v1'));
    await store.saveAsync(_state(4, note: 'v2'));
    // 模拟进程被杀导致主文件只剩半截
    final raw = await File(path).readAsString();
    await File(path)
        .writeAsString(raw.substring(0, raw.length ~/ 2), flush: true);

    final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
    expect(loaded.status, LoadStatus.ok);
    expect(loaded.state!.records.length, greaterThanOrEqualTo(2));
    expect(loaded.error, contains('回退备份'));
  });

  test('连续启动 30 次：数据稳定可读、无累积异常', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    await store.saveAsync(_state(20, note: 'boot'));
    for (var i = 0; i < 30; i++) {
      final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
      expect(loaded.status, LoadStatus.ok, reason: '第 ${i + 1} 次启动失败');
      expect(loaded.state!.records.length, 20);
      expect(loaded.state!.records.first.note, 'boot-0');
    }
  });

  test('长时间运行：连续 40 次保存/读取循环无损坏', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    final store = JsonStoreFile(path, keyPath: key);
    for (var i = 1; i <= 40; i++) {
      await store.saveAsync(_state(i % 10 + 1, note: 'loop$i'));
      final loaded = await JsonStoreFile(path, keyPath: key).loadAsync();
      expect(loaded.status, LoadStatus.ok);
      expect(loaded.state!.records.length, i % 10 + 1);
    }
  });

  test('空数据/损坏数据边界：空文件与垃圾内容均进入损坏保护', () async {
    final path = '${dir.path}/state.json';
    final key = '${dir.path}/key/k.txt';
    await File(path).writeAsString('');
    final empty = await JsonStoreFile(path, keyPath: key).loadAsync();
    expect(empty.status, LoadStatus.corrupt, reason: '空文件按损坏保护处理，不当作空账本覆盖');

    await File(path).writeAsString('not-json-and-not-cipher');
    final bad = await JsonStoreFile(path, keyPath: key).loadAsync();
    expect(bad.status, LoadStatus.corrupt);
    // 损坏文件仍原样保留，未清空
    expect(File(path).readAsStringSync(), 'not-json-and-not-cipher');
  });

  test('断网容错：连接失败时返回失败结果而非抛出未捕获异常', () async {
    final client = WebDavClient(WebDavConfig(
      url: 'http://127.0.0.1:1',
      user: 'u',
      pass: 'p',
      path: 'icost.json',
    ));
    final up = await client.upload('{"records":[]}');
    expect(up.ok, isFalse);
    expect(up.message, isNotEmpty);
    final down = await client.downloadNewest();
    expect(down.ok, isFalse);
  });
}
