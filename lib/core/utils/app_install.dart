import 'package:flutter/services.dart';

/// 调用原生安装 APK 的通道封装。检查本机版本、未知来源安装权限、拉起安装器。
class AppInstaller {
  static const MethodChannel _channel =
      MethodChannel('com.youshu.app/app_update');

  /// 读取本机应用版本（versionCode / versionName）。失败返回 null。
  static Future<Map<String, dynamic>?> appVersion() async {
    try {
      final r =
          await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      return r;
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 读取本机已安装 APK 路径（增量更新的差分基准）。失败返回 null。
  static Future<String?> baseApkPath() async {
    try {
      return await _channel.invokeMethod<String>('getBaseApkPath');
    } on PlatformException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 是否允许安装未知来源 APK（Android 8+ 需用户授权）。
  static Future<bool> canInstall() async {
    try {
      final r = await _channel.invokeMethod<bool>('canInstall');
      return r ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 打开「安装未知应用」系统设置页。
  static Future<void> openInstallSettings() async {
    try {
      await _channel.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  /// 拉起系统安装器安装指定路径的 APK。返回 null 表示成功，否则为错误文案。
  static Future<String?> install(String path) async {
    try {
      await _channel
          .invokeMethod('installApk', <String, dynamic>{'path': path});
      return null;
    } on PlatformException catch (e) {
      return _explain(e.code, e.message);
    } catch (e) {
      return '安装失败：$e';
    }
  }

  static String _explain(String code, String? msg) {
    switch (code) {
      case 'NO_FILE':
        return '安装包不存在，请重新下载';
      case 'NO_INSTALLER':
        return '系统没有可用的安装程序';
      case 'NO_PATH':
        return '安装包路径错误';
      default:
        return '安装失败：${msg ?? code}';
    }
  }

  /// 立即结束当前进程并重新拉起：用于「安装包已更新，但内存里还是旧代码」。
  static Future<void> restartNow() async {
    try {
      await _channel.invokeMethod('restartApp');
    } catch (_) {}
  }

  /// 安装完成后轮询本机版本：一旦发现已经装上新的 versionCode，
  /// 自动结束旧进程并重新拉起 App，避免用户还要手动杀掉后台才能用上新版。
  static void restartWhenUpdated(int fromCode) {
    if (fromCode <= 0) return;
    Future<void>(() async {
      for (var i = 0; i < 300; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        final v = await appVersion();
        final code = (v?['code'] as num?)?.toInt() ?? 0;
        if (code > 0 && code != fromCode) {
          try {
            await _channel.invokeMethod('restartApp');
          } catch (_) {}
          return;
        }
      }
    });
  }
}
