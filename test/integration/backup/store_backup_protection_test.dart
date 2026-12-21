import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(
      () async => dir = await Directory.systemTemp.createTemp('youshu-store-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('主文件损坏时回退 .bak，保存不得把损坏主文件复制成新 .bak', () async {
    final path = '${dir.path}/state.json';
    final file = File(path);
    final bak = File('$path.bak');
    final good = IcostState.fromJson(<String, dynamic>{'records': <dynamic>[]});
    file.writeAsStringSync(jsonEncode(good.toJson()), flush: true);

    // 第一次正常保存：主文件滚到 .bak
    final store = JsonStoreFile(path);
    final loaded = await store.loadAsync();
    expect(loaded.status, LoadStatus.ok);
    store.save(good);
    expect(bak.existsSync(), isTrue);
    final goodBakText = bak.readAsStringSync();

    // 模拟写到一半损坏：主文件变成非法 JSON，.bak 仍完好
    file.writeAsStringSync('{"records": [', flush: true);
    final fallback = JsonStoreFile(path);
    final r = await fallback.loadAsync();
    expect(r.status, LoadStatus.ok);
    expect(r.error, contains('备份'));

    // 从备份回退后的第一次保存：允许写主文件，但绝不能覆盖唯一的好备份
    fallback.save(good);
    // 落盘内容是密文，不能再按明文 JSON 比较；改为断言「不可明文读」+「能读回来」
    final written = file.readAsStringSync();
    expect(written.trimLeft().startsWith('{'), isFalse,
        reason: '数据文件不应是明文 JSON');
    final reread = JsonStoreFile(path);
    final back = await reread.loadAsync();
    expect(back.status, LoadStatus.ok);
    expect(back.state!.records.length, good.records.length);
    expect(bak.readAsStringSync(), goodBakText);
  });
}
