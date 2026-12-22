import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:youshu_app/data/datasources/record_photo.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/record_photo_image.dart';
import 'package:youshu_app/shared/widgets/record_photo_viewer.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

export 'package:youshu_app/shared/widgets/record_photo_viewer.dart'
    show RecordPhotoViewer;

/// 删除已不再被任何账单引用的照片文件（复制账单会共享同一路径，
/// 直接删会让原账单裂图）。调用前应先让当前记录脱离该路径。
Future<void> discardRecordPhotoIfOrphan(Store store, String? old) async {
  if (old == null || old.isEmpty) return;
  try {
    final used = store.records.any((r) => r.photo == old);
    if (!used) await RecordPhotoService.remove(old);
  } catch (_) {}
}

/// 账单凭证照片选择 / 预览 / 移除的通用组件。
///
/// 记录的 `photo` 字段可存三种值：本地文件路径（移动端）、data URL（Web）、
/// http(s) URL（旧数据），渲染统一走 [recordPhotoImage]。
///
/// 回调语义：
/// - [onChanged] 收到新路径表示已选图；
/// - [onChanged] 收到 null 表示用户确认移除（**是否删文件由调用方决定**，
///   编辑器在保存时才删旧文件，避免取消编辑导致旧照片丢失）。
class RecordPhotoField extends StatefulWidget {
  const RecordPhotoField({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final String? value;
  final ValueChanged<String?> onChanged;

  /// 紧凑模式：只渲染一个缩略图/加号块，不带文字标签。
  final bool compact;

  @override
  State<RecordPhotoField> createState() => _RecordPhotoFieldState();
}

/// 弹出凭证照片操作菜单：相册 / 拍照 / 查看大图 / 移除。
/// [RecordPhotoField] 与编辑器工具栏的 [RecordPhotoMenuButton] 共用，
/// 保证两处入口行为一致。
Future<void> showRecordPhotoMenu(
  BuildContext context,
  String? value,
  ValueChanged<String?> onChanged,
) async {
  final has = value != null && value.isNotEmpty;
  // 弹层 return 的是 String 动作标记（gallery/camera/remove），泛型必须是 String?。
  // 曾误写为 bool?，pop 时 String 无法赋给 bool? 抛类型异常，导致菜单关不掉、
  // 后续选图流程中断（真机表现为黑屏/无反应），且静态分析抓不到（pop 的 result 是 Object?）。
  final picked = await showModalBottomSheet<String?>(
    context: context,
    backgroundColor: pal.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('从相册选择'),
            onTap: () => Navigator.pop(ctx, _kPickGallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('拍照'),
            onTap: () => Navigator.pop(ctx, _kPickCamera),
          ),
          if (has)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: const Text('查看大图'),
              onTap: () {
                Navigator.pop(ctx, null);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => RecordPhotoViewer(photo: value),
                  ),
                );
              },
            ),
          if (has)
            ListTile(
              leading: Icon(Icons.delete_outline, color: pal.red),
              title: Text('移除照片', style: TextStyle(color: pal.red)),
              onTap: () => Navigator.pop(ctx, _kRemove),
            ),
        ],
      ),
    ),
  );
  if (picked == _kPickGallery || picked == _kPickCamera) {
    // 弹层退场动画未结束就拉起系统相机/相册，部分 ROM 会把弹层残留在旧画面上。
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!context.mounted) return;
    final source =
        picked == _kPickCamera ? ImageSource.camera : ImageSource.gallery;
    // 先主动申请运行时权限：Android 13+ 只声明不申请会直接黑屏。
    if (!await RecordPhotoService.ensurePermission(source)) {
      final denyError = RecordPhotoService.lastError;
      if (denyError != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(denyError),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: '去设置',
              onPressed: () => RecordPhotoService.openSettings(),
            ),
          ),
        );
      }
      return;
    }
    final path = await RecordPhotoService.pickAndSave(source);
    if (path != null) {
      onChanged(path);
      return;
    }
    final error = RecordPhotoService.lastError;
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error), behavior: SnackBarBehavior.floating),
      );
    }
  } else if (picked == _kRemove) {
    onChanged(null);
  }
}

const _kPickGallery = 'gallery';
const _kPickCamera = 'camera';
const _kRemove = 'remove';

class _RecordPhotoFieldState extends State<RecordPhotoField> {
  void _menu() {
    showRecordPhotoMenu(context, widget.value, widget.onChanged);
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.value != null && widget.value!.isNotEmpty;
    // 缩略图只需 72/96 逻辑像素，按 3 倍屏限幅解码（216/288px），
    // 避免每条账单都解码 1600px 原图把内存吃满。
    final img = has
        ? recordPhotoImage(
            widget.value,
            cacheWidth: (widget.compact ? 72 : 140) * 3,
          )
        : null;
    if (img == null && !has) {
      return GestureDetector(
        onTap: _menu,
        child: Container(
          width: widget.compact ? 72 : double.infinity,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pal.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: pal.secondary.withOpacity(0.35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_a_photo_outlined, size: 20, color: pal.tertiary),
              const SizedBox(height: 4),
              Text('凭证照片', style: TextStyle(fontSize: 11, color: pal.tertiary)),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: _menu,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: widget.compact ? 72 : 140,
              height: widget.compact ? 72 : 96,
              child: img ??
                  Container(
                    color: pal.surface,
                    alignment: Alignment.center,
                    child:
                        Icon(Icons.broken_image_outlined, color: pal.tertiary),
                  ),
            ),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.edit_outlined,
                  size: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// 编辑器工具栏用的照片入口：点击弹出相册 / 拍照 / 查看 / 移除菜单，
/// 行为与 [RecordPhotoField] 完全一致。
class RecordPhotoMenuButton extends StatelessWidget {
  const RecordPhotoMenuButton({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      icon: Icon(
        // 公开字段无法做空安全提升，用 ?. 判空
        (value?.isEmpty ?? true)
            ? Icons.add_a_photo_outlined
            : Icons.photo_outlined,
        size: 20,
      ),
      tooltip: '凭证照片',
      onPressed: () => showRecordPhotoMenu(context, value, onChanged),
    );
  }
}
