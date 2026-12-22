import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 账单凭证照片在 Android 上的最小原生配置回归测试。
/// image_picker 的相册与相机两条路径都依赖 CAMERA 声明；
/// 相机取景产生的临时文件还需要 FileProvider 覆盖 cacheDir。
void main() {
  group('Android 相机 / 相册配置', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');
    final filePaths = File('android/app/src/main/res/xml/file_paths.xml');

    test('声明 CAMERA 权限', () {
      expect(manifest.existsSync(), isTrue);
      final text = manifest.readAsStringSync();
      expect(
        text.contains('<uses-permission android:name="android.permission.CAMERA"/>'),
        isTrue,
        reason: '缺失 CAMERA 权限会导致 image_picker 相册与相机都静默失败',
      );
    });

    test('声明 Android 13+ 相册读取权限', () {
      final text = manifest.readAsStringSync();
      expect(
        text.contains('android.permission.READ_MEDIA_IMAGES'),
        isTrue,
        reason: 'HyperOS 等 ROM 相册选图也需要 READ_MEDIA_IMAGES',
      );
      expect(text.contains('android.permission.READ_EXTERNAL_STORAGE'), isTrue);
    });

    test('相机不是必备硬件', () {
      final text = manifest.readAsStringSync();
      expect(
        text.contains(
            '<uses-feature android:name="android.hardware.camera" android:required="false"/>'),
        isTrue,
        reason: '无摄像头设备也应能安装并使用相册选图',
      );
    });

    test('FileProvider 覆盖应用缓存目录', () {
      expect(filePaths.existsSync(), isTrue);
      expect(filePaths.readAsStringSync(), contains('<cache-path name="cache" path="." />'));
    });
  });
}
