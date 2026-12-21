/// Web 端没有文件系统：状态直接存 localStorage，导出让界面走「复制 JSON」。
Future<String> appStatePath() async => 'state';

/// Web 端密钥存在 localStorage 的独立键里（见 data_key_web.dart），
/// 这里的返回值只作为逻辑标识。
Future<String> appKeyPath() async => 'state.key';

Future<String?> writeExportFile(String name, String text) async => null;

Future<String> appDatabasePath() async => 'youshu.db';

Future<String?> writeExportBytes(String name, List<int> bytes) async => null;
