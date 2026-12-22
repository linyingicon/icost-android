import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// 移动端凭证照片渲染：`data:` → 内存图，`http(s):` → 网络图，其余按本地文件。
///
/// 全部按 [cacheWidth] / [cacheHeight] 限幅解码：缩略图与全屏预览都不应
/// 以原图分辨率占用内存（1600px 原图解码后约 10MB，多张叠加易卡死）。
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
  final f = File(photo);
  if (!f.existsSync()) return brokenWidget;
  return Image.file(
    f,
    fit: fit,
    width: width,
    height: height,
    cacheWidth: cacheWidth,
    cacheHeight: cacheHeight,
    gaplessPlayback: gaplessPlayback,
    frameBuilder: frameBuilder,
    errorBuilder: (_, __, ___) => brokenWidget,
  );
}

Widget _broken() => const SizedBox(
      width: 120,
      height: 120,
      child: Center(child: Icon(Icons.broken_image_outlined)),
    );
