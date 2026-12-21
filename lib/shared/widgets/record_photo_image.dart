import 'package:flutter/widgets.dart';

import 'package:youshu_app/shared/widgets/record_photo_image_stub.dart'
    if (dart.library.io) 'package:youshu_app/shared/widgets/record_photo_image_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/shared/widgets/record_photo_image_web.dart'
    as impl;

/// 账单凭证照片渲染：移动端读本地文件 / data URL / 网络 URL，
/// Web 端读 data URL / 网络 URL。无有效图片时返回 null，由调用方放占位。
Widget? recordPhotoImage(String? photo,
        {BoxFit fit = BoxFit.cover, double? width, double? height}) =>
    impl.recordPhotoImage(photo, fit: fit, width: width, height: height);
