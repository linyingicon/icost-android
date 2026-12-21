import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/security/biometric.dart';

void main() {
  test('生物识别封装：可用 / 已录入 / 验证结果按注入返回', () async {
    final auth =
        FakeBiometricAuth(available: true, enrolled: true, authResult: true);
    expect(await auth.isAvailable(), isTrue);
    expect(await auth.hasEnrolled(), isTrue);
    expect(await auth.authenticate(localizedReason: 'test'), isTrue);
  });

  test('生物识别封装：验证失败返回 false（回退密码）', () async {
    final auth = FakeBiometricAuth(authResult: false);
    expect(await auth.authenticate(localizedReason: 'test'), isFalse);
  });

  test('生物识别封装：设备不支持时 isAvailable 为 false', () async {
    final auth = FakeBiometricAuth(available: false, enrolled: false);
    expect(await auth.isAvailable(), isFalse);
    expect(await auth.hasEnrolled(), isFalse);
  });
}
