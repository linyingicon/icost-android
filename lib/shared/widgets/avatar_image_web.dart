import 'dart:convert';

import 'package:flutter/widgets.dart';

Widget? customAvatarImage(String? path, double size) {
  if (path == null || path.isEmpty) return null;
  if (!path.startsWith('data:image')) return null;
  final comma = path.indexOf(',');
  if (comma < 0) return null;
  try {
    final bytes = base64Decode(path.substring(comma + 1));
    return Image.memory(
      bytes,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  } catch (_) {
    return null;
  }
}
