/// 密钥持久化的平台实现：移动端写文件，Web 端写 localStorage。
export 'package:youshu_app/core/security/key_manager_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/core/security/key_manager_web.dart';
