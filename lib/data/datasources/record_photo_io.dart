import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// 账单凭证照片（IO 端）：选图压缩后落到应用文档目录的 `bill_photos/`，
/// 返回可供 `Image.file` 读取的本地路径。路径随整包状态一起备份 / 恢复。
///
/// 安全约束：`photo` 可能来自被导入/恢复的整包状态，[remove] 只允许删除
/// `bill_photos/` 目录内的文件，防止构造备份借删除操作清掉数据库或密钥。
class RecordPhotoService {
  static const dirName = 'bill_photos';

  /// 上一次选图失败原因；null 表示取消或成功。供 UI 给出可见提示，
  /// 避免权限缺失时静默失败、用户只看到黑屏。
  static String? lastError;

  /// 选图并保存。用户取消返回 null；失败也返回 null，但会写入 [lastError]。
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
      final base = await getApplicationDocumentsDirectory();
      final photos = Directory('${base.path}/$dirName');
      if (!await photos.exists()) await photos.create(recursive: true);
      final name =
          'ph${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}.jpg';
      final target = File('${photos.path}/$name');
      final bytes = await File(x.path).readAsBytes();
      await target.writeAsBytes(bytes, flush: true);
      return target.path;
    } catch (_) {
      lastError = source == ImageSource.camera
          ? '无法打开相机，请检查相机权限'
          : '无法读取相册，请检查照片权限';
      return null;
    }
  }

  /// 删除照片文件。仅允许删除 `bill_photos/` 目录内的路径，其余一律忽略。
  static Future<void> remove(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final base = await getApplicationDocumentsDirectory();
      final root = Directory('${base.path}/$dirName').absolute.path;
      final target = File(path).absolute.path;
      if (!target.startsWith('$root${Platform.pathSeparator}')) return;
      final f = File(target);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
