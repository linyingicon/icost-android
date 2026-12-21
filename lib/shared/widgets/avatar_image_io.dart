import 'dart:io';

import 'package:flutter/widgets.dart';

Widget? customAvatarImage(String? path, double size) {
  if (path == null || path.isEmpty) return null;
  final f = File(path);
  if (!f.existsSync()) return null;
  return Image.file(
    f,
    width: size,
    height: size,
    fit: BoxFit.cover,
    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
  );
}
