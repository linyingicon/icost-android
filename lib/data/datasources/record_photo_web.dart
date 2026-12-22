import 'dart:convert';

import 'package:image_picker/image_picker.dart';

/// 账单凭证照片（Web 端）：没有文件系统，选图后转成 data URL 存进记录字段
/// （跟随整包数据一起备份），渲染组件用 `Image.memory` 展示。
class RecordPhotoService {
  /// 与 IO 端保持同构：null 表示取消或成功，非空为失败原因。
  static String? lastError;

  /// Web 端选图由浏览器授权，无需运行时申请。
  static Future<bool> ensurePermission(ImageSource source) async => true;

  static Future<void> openSettings() async {}

  /// 选图并保存。用户取消或任何异常都返回 null，不向上抛。
  static Future<String?> pickAndSave(ImageSource source) async {
    lastError = null;
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (x == null) return null;
      final bytes = await x.readAsBytes();
      final mime = (x.mimeType == null || x.mimeType!.isEmpty)
          ? 'image/jpeg'
          : x.mimeType!;
      return 'data:$mime;base64,${base64Encode(bytes)}';
    } catch (_) {
      lastError = '无法读取照片，请检查浏览器文件权限';
      return null;
    }
  }

  /// Web 端照片即 data URL，没有独立文件需要删除。
  static Future<void> remove(String? path) async {}
}
