import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/security/key_manager_io.dart';
import 'package:youshu_app/core/security/secure_key_wrapper.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/models/models.dart';

class _FakeKeyStore implements SecureKeyChannel {
  bool available = true;
  bool failUnwrap = false;
  int wrapCalls = 0;
  int unwrapCalls = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<String?> wrap(String keyBase64) async {
    wrapCalls++;
    return base64Encode(utf8.encode('FAKEKS:$keyBase64'));
  }

  @override
  Future<String?> unwrap(String wrapped) async {
    unwrapCalls++;
    if (failUnwrap) return null;
    try {
      final text = utf8.decode(base64Decode(wrapped));
      if (!text.startsWith('FAKEKS:')) return null;
      return text.substring('FAKEKS:'.length);
    } catch (_) {
      return null;
    }
  }
}

IcostState _state(int n, {String note = 'ks'}) =>
    IcostState.fromJson(<String, dynamic>{
      'version': 1,
      'ledger': '默认账本',
      'records': <dynamic>[
        for (var i = 0; i < n; i++)
          <String, dynamic>{
            'id': 'k$i',
            'type': 'expense',
            'amount': 10.0 + i,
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
          'balance': 1000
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
  late _FakeKeyStore fake;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('youshu-keystore-');
    fake = _FakeKeyStore();
    debugSecureKeyChannelOverride = fake;
  });

  tearDown(() async {
    debugSecureKeyChannelOverride = null;
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('密钥落盘为 Android Keystore 封装格式（YSK2:），不含明文密钥', () async {
    final path = '${dir.path}/state.json';
    final keyPath = '${dir.path}/key/icost_data.key';
    final store = JsonStoreFile(path, keyPath: keyPath);
    await store.saveAsync(_state(4));
    final keyFile = File(keyPath).readAsStringSync();
    expect(keyFile.startsWith(kKeystoreKeyPrefix), isTrue);
    expect(fake.wrapCalls, 1);
    // 原始明文密钥不应出现在密钥文件中
    final unwrapped =
        await fake.unwrap(keyFile.substring(kKeystoreKeyPrefix.length));
    expect(unwrapped, isNotNull);
    expect(keyFile.contains(unwrapped!), isFalse);

    // 重新加载：经 Keystore 解封后读取数据
    final res = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.length, 4);
    expect(fake.unwrapCalls, greaterThanOrEqualTo(1));
  });

  test('旧明文密钥文件首次读取自动升级为 Keystore 封装，数据保持可读', () async {
    final path = '${dir.path}/state.json';
    final keyPath = '${dir.path}/key/icost_data.key';
    // 先用无封装环境写入旧明文密钥 + 密文数据
    debugSecureKeyChannelOverride = null;
    final legacy = JsonStoreFile(path, keyPath: keyPath);
    await legacy.saveAsync(_state(3, note: 'legacy'));
    final plainKey = File(keyPath).readAsStringSync().trim();
    expect(plainKey.startsWith(kKeystoreKeyPrefix), isFalse);

    // 启用封装后重新读取：密钥文件升级为 YSK2，数据仍可解
    debugSecureKeyChannelOverride = fake;
    final res = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.length, 3);
    expect(
        File(keyPath).readAsStringSync().trim().startsWith(kKeystoreKeyPrefix),
        isTrue);
    expect((await JsonStoreFile(path, keyPath: keyPath).loadAsync()).status,
        LoadStatus.ok);
  });

  test('Keystore 解封失败：进入损坏保护，不生成新密钥、不覆盖原密钥与数据', () async {
    final path = '${dir.path}/state.json';
    final keyPath = '${dir.path}/key/icost_data.key';
    await JsonStoreFile(path, keyPath: keyPath).saveAsync(_state(2));
    final keyBefore = File(keyPath).readAsStringSync();
    final dataBefore = File(path).readAsStringSync();

    fake.failUnwrap = true;
    final res = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
    expect(res.status, LoadStatus.corrupt);
    expect(File(keyPath).readAsStringSync(), keyBefore);
    expect(File(path).readAsStringSync(), dataBefore);
  });

  test('异步密钥加载遇到非法密钥文件不覆盖原文件', () async {
    final keyPath = '${dir.path}/key/icost_data.key';
    final f = File(keyPath);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync('not-a-valid-key');
    await expectLater(loadOrCreateDataKeyAsync(keyPath), throwsStateError);
    expect(f.readAsStringSync(), 'not-a-valid-key');
  });

  test('无 Keystore 环境（桌面/测试）回退历史明文密钥，兼容旧行为', () async {
    debugSecureKeyChannelOverride = null;
    final path = '${dir.path}/state.json';
    final keyPath = '${dir.path}/key/icost_data.key';
    await JsonStoreFile(path, keyPath: keyPath).saveAsync(_state(2));
    expect(
        File(keyPath).readAsStringSync().trim().startsWith(kKeystoreKeyPrefix),
        isFalse);
    final res = await JsonStoreFile(path, keyPath: keyPath).loadAsync();
    expect(res.status, LoadStatus.ok);
    expect(res.state!.records.length, 2);
  });
}
