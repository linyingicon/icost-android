import 'dart:typed_data';

/// Web 端不提供图片分享，界面会降级为复制文字摘要。
Future<bool> shareReportImage(Uint8List bytes,
        {String name = 'icost-report', String? text}) async =>
    false;
