import 'dart:convert';

import 'package:image_picker/image_picker.dart';

/// Web 端头像：没有文件系统，选图后转成 data URL 直接存进资料字段
/// （跟随账号数据一起备份），头像组件用 Image.memory 渲染。
class AvatarService {
  /// 选图并保存。用户取消或任何异常都返回 null，不向上抛。
  static Future<String?> pickAndSave(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 1024,
        maxHeight: 1024,
      );
      if (x == null) return null;
      final bytes = await x.readAsBytes();
      final mime = (x.mimeType == null || x.mimeType!.isEmpty)
          ? 'image/jpeg'
          : x.mimeType!;
      return 'data:$mime;base64,${base64Encode(bytes)}';
    } catch (_) {
      return null;
    }
  }

  /// Web 端头像即 data URL，没有独立文件需要删除。
  static Future<void> remove(String? path) async {}
}
