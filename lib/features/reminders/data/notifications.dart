/// 每日记账提醒：移动端走系统本地通知；Web 端（浏览器）不支持后台定时通知，
/// 用空实现保持接口一致。
export 'package:youshu_app/features/reminders/data/notifications_stub.dart'
    if (dart.library.io) 'package:youshu_app/features/reminders/data/notifications_io.dart';
