// 月度报告图片分享：移动端走系统分享面板；Web 返回 false，由界面降级为复制摘要。
export 'package:youshu_app/features/analytics/data/report_share_stub.dart'
    if (dart.library.io) 'package:youshu_app/features/analytics/data/report_share_io.dart';
