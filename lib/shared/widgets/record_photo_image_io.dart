import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// 移动端凭证照片渲染：`data:` → 内存图，`http(s):` → 网络图，其余按本地文件。
Widget? recordPhotoImage(String? photo,
    {BoxFit fit = BoxFit.cover, double? width, double? height}) {
  if (photo == null || photo.isEmpty) return null;
  if (photo.startsWith('data:')) {
    try {
      final b64 = photo.split(',').last;
      return Image.memory(base64Decode(b64),
          fit: fit, width: width, height: height, gaplessPlayback: true);
    } catch (_) {
      return null;
    }
  }
  if (photo.startsWith('http://') || photo.startsWith('https://')) {
    return Image.network(photo,
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _broken());
  }
  final f = File(photo);
  if (!f.existsSync()) return _broken();
  return Image.file(f,
      fit: fit,
      width: width,
      height: height,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => _broken());
}

Widget _broken() => const SizedBox(
      width: 120,
      height: 120,
      child: Center(child: Icon(Icons.broken_image_outlined)),
    );
