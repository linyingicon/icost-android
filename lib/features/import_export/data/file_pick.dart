/// 选择本机 Excel 文件：Android 走原生文档选择器；其余平台不支持时返回 null。
library;

export 'file_pick_stub.dart'
    if (dart.library.io) 'file_pick_io.dart';
