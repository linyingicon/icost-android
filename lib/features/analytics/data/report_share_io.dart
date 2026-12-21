import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const MethodChannel _channel = MethodChannel('com.youshu.app/share');

/// 把 PNG 写到临时目录并唤起系统分享面板。
/// 返回 false 表示当前平台不支持（Web / 原生通道不可用），由界面降级处理。
Future<bool> shareReportImage(Uint8List bytes,
    {String name = 'icost-report', String? text}) async {
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$name.png');
    await file.writeAsBytes(bytes, flush: true);
    final ok = await _channel
        .invokeMethod<bool>('shareImage', {'path': file.path, 'text': text});
    return ok ?? false;
  } catch (_) {
    return false;
  }
}
