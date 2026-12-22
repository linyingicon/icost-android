import 'dart:convert';

import 'package:flutter/material.dart';

/// Web 端凭证照片渲染：`data:` → 内存图，`http(s):` → 网络图；
/// 本地文件路径在 Web 上不可读，显示占位（该路径来自移动端备份）。
Widget? recordPhotoImage(
  String? photo, {
  BoxFit fit = BoxFit.cover,
  double? width,
  double? height,
  int? cacheWidth,
  int? cacheHeight,
  bool gaplessPlayback = true,
  ImageFrameBuilder? frameBuilder,
  Widget? loadingPlaceholder,
  Widget? broken,
}) {
  if (photo == null || photo.isEmpty) return null;
  final brokenWidget = broken ?? _broken();
  if (photo.startsWith('data:')) {
    try {
      final b64 = photo.split(',').last;
      return Image.memory(
        base64Decode(b64),
        fit: fit,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        gaplessPlayback: gaplessPlayback,
        frameBuilder: frameBuilder,
        errorBuilder: (_, __, ___) => brokenWidget,
      );
    } catch (_) {
      return brokenWidget;
    }
  }
  if (photo.startsWith('http://') || photo.startsWith('https://')) {
    return Image.network(
      photo,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      gaplessPlayback: gaplessPlayback,
      frameBuilder: frameBuilder,
      loadingBuilder: loadingPlaceholder == null
          ? null
          : (ctx, child, progress) =>
              progress == null ? child : loadingPlaceholder,
      errorBuilder: (_, __, ___) => brokenWidget,
    );
  }
  return brokenWidget;
}

Widget _broken() => const SizedBox(
      width: 120,
      height: 120,
      child: Center(child: Icon(Icons.broken_image_outlined)),
    );
