import 'dart:typed_data';

import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('com.youshu.app/file_pick');

/// 打开系统文件选择器选择 .xlsx，返回文件字节；取消 / 平台不支持返回 null。
Future<Uint8List?> pickXlsxBytes() async {
  try {
    final r = await _channel.invokeMethod<Uint8List>('pickXlsx');
    return r;
  } catch (_) {
    return null;
  }
}
