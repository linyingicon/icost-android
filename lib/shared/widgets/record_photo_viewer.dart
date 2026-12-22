import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:youshu_app/shared/widgets/record_photo_image.dart';

/// 在后台 isolate 解码 data URL 的 base64，避免大图在主线程同步解码卡死界面。
Uint8List? _decodeDataUrl(String photo) {
  try {
    final idx = photo.indexOf(',');
    if (idx < 0) return null;
    return base64Decode(photo.substring(idx + 1));
  } catch (_) {
    return null;
  }
}

/// 账单凭证全屏查看器（图片预览统一入口）。
///
/// 与旧实现的差异：
/// - 不再先给一整块纯黑再干等解码：解码期间显示进度与「加载中」文字；
/// - 按屏幕尺寸限幅解码（[cacheWidth]），避免超大图占满内存导致卡死 / 闪退；
/// - data URL 的 base64 放到后台 isolate 解码，主线程不阻塞；
/// - 支持双指缩放（最大 4 倍）与双击放大，点空白处或返回键关闭。
class RecordPhotoViewer extends StatefulWidget {
  const RecordPhotoViewer({super.key, required this.photo});

  final String photo;

  @override
  State<RecordPhotoViewer> createState() => _RecordPhotoViewerState();
}

class _RecordPhotoViewerState extends State<RecordPhotoViewer> {
  Future<Uint8List?>? _bytesFuture;
  bool _isDataUrl = false;

  /// 双击放大用：1x / 2.5x 切换。
  final TransformationController _tc = TransformationController();
  TapDownDetails? _lastTap;

  @override
  void initState() {
    super.initState();
    _isDataUrl = widget.photo.startsWith('data:');
    if (_isDataUrl) {
      final photo = widget.photo;
      _bytesFuture = compute(_decodeDataUrl, photo);
    }
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final zoomed = _tc.value.getMaxScaleOnAxis() > 1.2;
    _tc.value = zoomed
        ? Matrix4.identity()
        : Matrix4.diagonal3Values(2.5, 2.5, 1);
  }

  void _onTapUp(TapUpDetails d) {
    final prev = _lastTap;
    _lastTap = TapDownDetails(globalPosition: d.globalPosition);
    if (prev != null &&
        (prev.globalPosition - d.globalPosition).distance < 30) {
      _lastTap = null;
      _toggleZoom();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('凭证照片', style: TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            tooltip: '重置缩放',
            onPressed: () => _tc.value = Matrix4.identity(),
            icon: const Icon(Icons.zoom_out_map_outlined),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (ctx, cons) {
          final dpr = MediaQuery.of(ctx).devicePixelRatio;
          // 限幅解码：按屏幕宽度（含 2 倍余量）解码，最长边不会超过约 2 屏，
          // 避免原图（如 4000×3000）解码出数十 MB 位图把内存打满。
          final cacheSide = (cons.maxWidth * dpr * 2).round().clamp(720, 2160);
          return InteractiveViewer(
            transformationController: _tc,
            minScale: 1,
            maxScale: 4,
            panEnabled: true,
            child: Center(
              child: GestureDetector(
                onTapUp: _onTapUp,
                child: _isDataUrl
                    ? _buildDataUrlImage(cacheSide)
                    : _buildImage(cacheSide),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDataUrlImage(int cacheSide) {
    return FutureBuilder<Uint8List?>(
      future: _bytesFuture,
      builder: (ctx, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _PhotoLoading(label: '正在解码图片');
        }
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return const _PhotoBroken();
        return Image.memory(
          bytes,
          fit: BoxFit.contain,
          cacheWidth: cacheSide,
          gaplessPlayback: true,
          frameBuilder: _frameBuilder,
          errorBuilder: (_, __, ___) => const _PhotoBroken(),
        );
      },
    );
  }

  Widget _buildImage(int cacheSide) {
    final img = recordPhotoImage(
      widget.photo,
      fit: BoxFit.contain,
      cacheWidth: cacheSide,
      gaplessPlayback: true,
      frameBuilder: _frameBuilder,
      loadingPlaceholder: const _PhotoLoading(label: '正在加载图片'),
      broken: const _PhotoBroken(),
    );
    return img ?? const _PhotoBroken();
  }

  Widget _frameBuilder(
      BuildContext ctx, Widget child, int? frame, bool wasSync) {
    // 首帧未就绪时显示加载态，避免整屏纯黑让人以为卡死
    if (frame == null) return const _PhotoLoading(label: '正在渲染图片');
    if (wasSync) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: child,
    );
  }
}

class _PhotoLoading extends StatelessWidget {
  const _PhotoLoading({this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(
              strokeWidth: 2.2, color: Colors.white70),
        ),
        if (label != null) ...[
          const SizedBox(height: 12),
          Text(label!,
              style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ],
    );
  }
}

class _PhotoBroken extends StatelessWidget {
  const _PhotoBroken();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.broken_image_outlined, size: 40, color: Colors.white38),
        const SizedBox(height: 8),
        const Text('图片无法加载，文件可能已丢失',
            style: TextStyle(fontSize: 12, color: Colors.white54)),
      ],
    );
  }
}
