import 'package:local_auth/local_auth.dart';

/// 系统生物识别（指纹 / 面容）封装。
///
/// 与业务解耦：LockPage / PasswordPage 只依赖 [BiometricAuth]，
/// 测试可用 [FakeBiometricAuth] 注入，避免真机权限弹窗。
abstract class BiometricAuth {
  /// 本机是否支持生物识别（有硬件）
  Future<bool> isAvailable();

  /// 是否已录入生物特征（指纹/面容）
  Future<bool> hasEnrolled();

  /// 发起验证，成功返回 true；用户取消或失败返回 false。
  Future<bool> authenticate({required String localizedReason});
}

class SystemBiometricAuth implements BiometricAuth {
  final LocalAuthentication _auth;

  SystemBiometricAuth({LocalAuthentication? auth})
      : _auth = auth ?? LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> hasEnrolled() async {
    try {
      final types = await _auth.getAvailableBiometrics();
      return types.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate({required String localizedReason}) async {
    try {
      return await _auth.authenticate(
        localizedReason: localizedReason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}

/// 测试替身：可预设可用性与验证结果
class FakeBiometricAuth implements BiometricAuth {
  bool available;
  bool enrolled;
  bool authResult;

  FakeBiometricAuth({
    this.available = true,
    this.enrolled = true,
    this.authResult = true,
  });

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> hasEnrolled() async => enrolled;

  @override
  Future<bool> authenticate({required String localizedReason}) async =>
      authResult;
}
