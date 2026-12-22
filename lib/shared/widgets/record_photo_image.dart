import 'package:flutter/widgets.dart';

import 'package:youshu_app/shared/widgets/record_photo_image_stub.dart'
    if (dart.library.io) 'package:youshu_app/shared/widgets/record_photo_image_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/shared/widgets/record_photo_image_web.dart'
    as impl;

/// 账单凭证照片渲染：移动端读本地文件 / data URL / 网络 URL，
/// Web 端读 data URL / 网络 URL。无有效图片时返回 null，由调用方放占位。
///
/// [cacheWidth] / [cacheHeight] 用于限幅解码：缩略图和全屏预览都应传入，
/// 否则会按原图分辨率解码（大图容易内存暴涨、界面卡顿甚至闪退）。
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
    impl.recordPhotoImage(
      photo,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      gaplessPlayback: gaplessPlayback,
      frameBuilder: frameBuilder,
      loadingPlaceholder: loadingPlaceholder,
      broken: broken,
    );
