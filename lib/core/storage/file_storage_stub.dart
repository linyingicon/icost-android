Future<String> appStatePath() async => throw UnsupportedError('当前平台不支持本地文件存储');

Future<String> appKeyPath() async => 'state.key';

Future<String?> writeExportFile(String name, String text) async => null;

Future<String> appDatabasePath() async => 'youshu.db';

Future<String?> writeExportBytes(String name, List<int> bytes) async => null;
