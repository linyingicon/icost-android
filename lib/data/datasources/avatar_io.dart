import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// 账号头像：从相册 / 相机选一张图，压缩后落到应用文档目录的固定文件，
/// 返回可供 [Image.file] 直接读取的本地路径。整包状态（profile.raw['avatarPath']）
/// 只记录这个路径，跟随数据一起备份 / 恢复，因此头像会随账号数据持久化。
class AvatarService {
  static const fileName = 'icost_avatar.jpg';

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
      final dir = await getApplicationDocumentsDirectory();
      final target = File('${dir.path}/$fileName');
      final bytes = await File(x.path).readAsBytes();
      await target.writeAsBytes(bytes, flush: true);
      return target.path;
    } catch (_) {
      return null;
    }
  }

  /// 移除头像文件。失败静默，只清掉状态里的路径即可。
  ///
  /// 路径来自整包状态（可被导入 / 云端恢复伪造），必须限制为应用文档目录下
  /// 的固定头像文件，否则构造一份备份就能删除数据库或密钥文件。
  static Future<void> remove(String? path) async {
    if (path == null || path.isEmpty) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final expected = File('${dir.path}/$fileName').absolute.path;
      final target = File(path).absolute.path;
      if (target != expected) return;
      final f = File(expected);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
