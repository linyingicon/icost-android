import 'package:flutter/widgets.dart';

import 'package:youshu_app/shared/widgets/avatar_image_stub.dart'
    if (dart.library.io) 'package:youshu_app/shared/widgets/avatar_image_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/shared/widgets/avatar_image_web.dart'
    as impl;

/// 按头像路径取自定义头像图：移动端读本地文件，Web 端解析 data URL。
/// 没有可用头像时返回 null，由调用方回退到默认头像。
Widget? customAvatarImage(String? path, double size) =>
    impl.customAvatarImage(path, size);
