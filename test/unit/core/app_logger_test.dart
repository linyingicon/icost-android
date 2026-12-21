import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/logging/app_logger.dart';

void main() {
  group('AppLogger 脱敏与缓存', () {
    test('密码 / token / Authorization 等键值被脱敏', () {
      final out = AppLogger.redactSensitive(
          'login password=Passw0rd! token: abc.def Authorization: Basic xyz');
      expect(out, isNot(contains('Passw0rd!')));
      expect(out, isNot(contains('abc.def')));
      expect(out, contains('***'));
    });

    test('JSON 风格的敏感字段被脱敏', () {
      final out =
          AppLogger.redactSensitive('{"username":"u1","password":"s3cret"}');
      expect(out, isNot(contains('s3cret')));
      expect(out, contains('"password": "***"'));
      expect(out, contains('u1'));
    });

    test('中文密码 / 密钥被脱敏', () {
      final out = AppLogger.redactSensitive('云同步密码：MyPass123 结束');
      expect(out, isNot(contains('MyPass123')));
      expect(out, contains('密码=***'));
    });

    test('Bearer token 完整脱敏', () {
      final out = AppLogger.redactSensitive(
          'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig');
      expect(out, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(out, isNot(contains('payload')));
    });

    test('PEM 私钥块被替换', () {
      final out = AppLogger.redactSensitive(
          'x -----BEGIN PRIVATE KEY-----MIIEvQIBADANBg-----END PRIVATE KEY----- y');
      expect(out, contains('[REDACTED PRIVATE KEY]'));
      expect(out, isNot(contains('MIIEvQIBADANBg')));
    });

    test('写入的日志在内存缓存中为脱敏副本', () {
      AppLogger.clearRecent();
      AppLogger.error('save failed password=topsecret',
          scope: 'unit', error: Exception('token=leaked123'));
      expect(AppLogger.recent, isNotEmpty);
      final last = AppLogger.recent.last;
      expect(last.level, AppLogLevel.error);
      expect(last.scope, 'unit');
      expect(last.toString(), isNot(contains('topsecret')));
      expect(last.toString(), isNot(contains('leaked123')));
      AppLogger.clearRecent();
      expect(AppLogger.recent, isEmpty);
    });
  });
}
