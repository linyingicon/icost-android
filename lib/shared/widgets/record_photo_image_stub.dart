import 'package:flutter/widgets.dart';

/// 无文件系统 / 无图片能力的兜底实现（保留给不支持的平台）。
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
}) =>
    null;
