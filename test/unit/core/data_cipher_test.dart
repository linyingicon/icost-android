import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/security/encryption_service.dart';

IcostState _state(int n) => IcostState.fromJson(<String, dynamic>{
      'records': [
        for (var i = 0; i < n; i++)
          {'id': 'r$i', 'type': 'expense', 'amount': 10 + i, 'note': '餐饮 $i'}
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DataCipher', () {
    test('加密后能用同一把密钥解回原文', () {
      final cipher = DataCipher.fromKeyBytes(List<int>.generate(32, (i) => i));
      const plain = '{"records":[{"id":"r1","amount":12.5,"note":"午餐"}]}';
      final sealed = cipher.seal(plain);
      expect(DataCipher.isSealed(sealed), isTrue);
      expect(sealed.contains('午餐'), isFalse, reason: '密文里不应出现明文内容');
      expect(cipher.open(sealed), plain);
    });

    test('每次加密的密文不同（随机 nonce），但都能解回', () {
      final cipher = DataCipher.fromKeyBytes(List<int>.filled(32, 7));
      final a = cipher.seal('same');
      final b = cipher.seal('same');
      expect(a, isNot(b));
      expect(cipher.open(a), 'same');
      expect(cipher.open(b), 'same');
    });

    test('换一把密钥解不开，返回 null', () {
      final a = DataCipher.fromKeyBytes(List<int>.filled(32, 1));
      final b = DataCipher.fromKeyBytes(List<int>.filled(32, 2));
      final sealed = a.seal('{"records":[]}');
      expect(b.open(sealed), isNull);
    });

    test('旧版明文内容原样返回，不被当作损坏', () {
      final cipher = DataCipher.fromKeyBytes(List<int>.filled(32, 3));
      const legacy = '{"records":[{"id":"r1"}]}';
      expect(DataCipher.isSealed(legacy), isFalse);
      expect(cipher.open(legacy), legacy);
    });

    test('密文被截断时返回 null 而不是抛异常', () {
      final cipher = DataCipher.fromKeyBytes(List<int>.filled(32, 4));
      final sealed = cipher.seal('{"records":[]}');
      final broken = sealed.substring(0, sealed.length - 8);
      expect(cipher.open(broken), isNull);
    });
  });

  group('落盘加密', () {
    late Directory dir;
    setUp(() async =>
        dir = await Directory.systemTemp.createTemp('youshu-crypto-'));
    tearDown(() async {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    test('保存后磁盘是密文，重新打开能还原全部数据', () async {
      final path = '${dir.path}/state.json';
      final file = JsonStoreFile(path);
      file.save(_state(3));

      final raw = File(path).readAsStringSync();
      expect(raw.trimLeft().startsWith('{'), isFalse, reason: '磁盘内容不能是明文 JSON');
      expect(raw.contains('餐'), isFalse, reason: '备注文本不应出现在磁盘密文里');

      final reopened = JsonStoreFile(path);
      final r = await reopened.loadAsync();
      expect(r.status, LoadStatus.ok);
      expect(r.state!.records.length, 3);
      expect(r.state!.records.first.note, contains('餐饮'));
    });

    test('老版本明文文件可直接读取，下次保存自动转成密文', () async {
      final path = '${dir.path}/state.json';
      File(path).writeAsStringSync(jsonEncode(_state(2).toJson()), flush: true);

      final file = JsonStoreFile(path);
      final r = await file.loadAsync();
      expect(r.status, LoadStatus.ok, reason: '明文文件必须仍能打开（向后兼容）');
      expect(r.state!.records.length, 2);

      file.save(r.state!);
      expect(File(path).readAsStringSync().trimLeft().startsWith('{'), isFalse);
      final again = await JsonStoreFile(path).loadAsync();
      expect(again.state!.records.length, 2);
    });

    test('.bak 与每日快照读出的是明文，恢复入口可用', () async {
      final path = '${dir.path}/state.json';
      final file = JsonStoreFile(path);
      final day = DateTime(2026, 12, 1, 9);
      file.save(_state(1));
      expect(file.snapshot(now: day), isNotNull);
      file.save(_state(4)); // 触发 .bak 滚动

      final snapText = file.readSnapshotText('2026-12-01');
      expect(snapText, isNotNull);
      expect((jsonDecode(snapText!) as Map)['records'], hasLength(1));

      final bakText = file.readBackupText();
      expect(bakText, isNotNull);
      expect((jsonDecode(bakText!) as Map)['records'], hasLength(1));
      expect(file.backupInfo?.count, 1);
      expect(file.listSnapshots().first.count, 1);
    });
    test('密钥文件丢失时报「密钥丢失」而不是「文件损坏」', () async {
      final path = '${dir.path}/state.json';
      final keyPath = '${dir.path}/support/icost_data.key';
      JsonStoreFile(path, keyPath: keyPath).save(_state(2));
      File(keyPath).deleteSync();

      final r = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
      expect(r.status, LoadStatus.corrupt);
      expect(r.error, contains('密钥'), reason: '换机只恢复数据文件时应给出可执行的提示');
    });
  });
}
