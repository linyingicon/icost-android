import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/core/security/encryption_service.dart';

/// 任务 09：加密数据兼容检查。
///
/// 已有测试覆盖同实例往返、错误密钥/篡改/截断、未压缩旧密文、明文兼容。
/// 本文件补齐「跨会话/跨设备兼容」视角：同一把密钥字符串跨实例解密历史密文，
/// 中文/emoji/大 JSON 的 gzip 往返，deriveSubkey 用途隔离与稳定性。

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('任务09 加密数据兼容', () {
    test('跨会话：同一密钥字符串在不同实例间可解密历史密文', () {
      final key = DataCipher.generateKey();
      final historicalPlain =
          '{"version":1,"records":[{"id":"old","note":"历史账单"}]}';
      // 会话 A 加密
      final sealedA = DataCipher.fromKeyString(key).seal(historicalPlain);
      // 会话 B（App 重启后重新构造实例）解密
      final openedB = DataCipher.fromKeyString(key).open(sealedA);
      expect(openedB, historicalPlain);
      // 会话 C 再加密，会话 A 仍能解（格式稳定）
      final sealedC = DataCipher.fromKeyString(key).seal(openedB!);
      expect(DataCipher.fromKeyString(key).open(sealedC), historicalPlain);
    });

    test('中文/emoji/特殊字符 + 大数据 gzip 往返无损', () {
      final key = DataCipher.generateKey();
      final cipher = DataCipher.fromKeyString(key);
      final big = <String, dynamic>{
        'version': 1,
        'notes': [
          '中文账单 💰 测试',
          '特殊字符 <>&"\'\\ / \n\t',
          for (var i = 0; i < 500; i++) '重复字段值 $i · 中文内容',
        ],
      };
      final plain = jsonEncode(big);
      final sealed = cipher.seal(plain);
      expect(sealed.startsWith(DataCipher.sealedPrefix), isTrue);
      // gzip 压缩应显著减小体积（重复字段多）
      expect(sealed.length, lessThan(plain.length));
      expect(cipher.open(sealed), plain);
      // 跨实例解密一致
      expect(DataCipher.fromKeyString(key).open(sealed), plain);
    });

    test('deriveSubkey 用途隔离且稳定：同用途结果一致，不同用途不同', () {
      final key = DataCipher.generateKey();
      final db1 = DataCipher.deriveSubkey(key, 'youshu-sqlcipher-v1');
      final db2 = DataCipher.deriveSubkey(key, 'youshu-sqlcipher-v1');
      final backup = DataCipher.deriveSubkey(key, 'backup-v1');
      expect(db1, db2, reason: '同一密钥/用途派生结果必须稳定');
      expect(db1, isNot(backup), reason: '不同用途应派生不同子密钥');
      expect(db1.length, 64, reason: '32 字节 = 64 位十六进制');
      // 不同主密钥派生不同
      final other = DataCipher.deriveSubkey(
          DataCipher.generateKey(), 'youshu-sqlcipher-v1');
      expect(db1, isNot(other));
    });

    test('子密钥派生是纯 hex 且对同一主密钥用途稳定（可作 SQLCipher key）', () {
      final master = DataCipher.generateKey();
      final sub = DataCipher.deriveSubkey(master, 'youshu-sqlcipher-v1');
      // 64 位十六进制（32 字节），可直接作为 SQLCipher 的 raw key。
      expect(sub.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(sub), isTrue);
      // HMAC 派生：同一输入恒定，跨会话可重现。
      expect(
        DataCipher.deriveSubkey(master, 'youshu-sqlcipher-v1'),
        sub,
      );
      // 用途 / 主密钥任一变化都改变派生结果（隔离性）。
      expect(DataCipher.deriveSubkey(master, 'other-purpose'), isNot(sub));
      expect(
        DataCipher.deriveSubkey(
            DataCipher.generateKey(), 'youshu-sqlcipher-v1'),
        isNot(sub),
      );
    });

    test('空明文与纯空白明文加解密往返无损（GZip 边界）', () {
      final cipher = DataCipher.fromKeyString(DataCipher.generateKey());
      for (final plain in ['', '   ', '\n\t']) {
        final sealed = cipher.seal(plain);
        expect(cipher.open(sealed), plain);
        expect(DataCipher.isSealed(sealed), isTrue);
      }
    });

    test('混合格式兼容：同一份历史明文加密后，旧读取器仍能按明文方式读取', () {
      final key = DataCipher.generateKey();
      final cipher = DataCipher.fromKeyString(key);
      const legacyPlain = '{"version":1,"records":[]}';
      // 未加密的历史明文
      expect(cipher.open(legacyPlain), legacyPlain);
      expect(DataCipher.isSealed(legacyPlain), isFalse);
      // 新写入的密文被正确识别
      final sealed = cipher.seal(legacyPlain);
      expect(DataCipher.isSealed(sealed), isTrue);
      expect(cipher.open(sealed), legacyPlain);
      // 密钥错误时不误把密文当明文返回
      expect(
        DataCipher.fromKeyString(DataCipher.generateKey()).open(sealed),
        isNull,
      );
    });
  });
}
