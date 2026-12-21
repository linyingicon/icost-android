import 'package:youshu_app/core/storage/file_storage_stub.dart'
    if (dart.library.io) 'package:youshu_app/core/storage/file_storage_io.dart'
    if (dart.library.js_interop) 'package:youshu_app/core/storage/file_storage_web.dart'
    as impl;

/// 本地数据文件路径（移动端是文件绝对路径，Web 端是 localStorage 键）
Future<String> appStatePath() => impl.appStatePath();

/// 落盘加密的密钥文件路径。移动端放在应用支持目录，
/// 与数据文件所在目录分离，避免数据文件被单独拷走后连同密钥一起泄露。
Future<String> appKeyPath() => impl.appKeyPath();

/// SQLite 主数据库路径（旧 JSON 文件保留作迁移回退）。
Future<String> appDatabasePath() => impl.appDatabasePath();

/// 导出文本到本地。移动端写入应用目录并返回路径；
/// Web 端没有文件系统，返回 null（界面退化为复制到剪贴板）。
Future<String?> writeExportFile(String name, String text) =>
    impl.writeExportFile(name, text);

/// 导出二进制文件到本地（Excel .xlsx 等）；Web 端返回 null。
Future<String?> writeExportBytesFile(String name, List<int> bytes) =>
    impl.writeExportBytes(name, bytes);
