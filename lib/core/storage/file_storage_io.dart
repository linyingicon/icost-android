import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String> appStatePath() async {
  final dir = await getApplicationDocumentsDirectory();
  return '${dir.path}/icost_state.json';
}

/// 加密密钥文件：放「应用支持目录」而不是文档目录，
/// 既与数据文件分开，也不会随用户可见的文档备份一起被拷走。
Future<String> appDatabasePath() async {
  final dir = await getApplicationDocumentsDirectory();
  return '${dir.path}/youshu.db';
}

Future<String> appKeyPath() async {
  final dir = await getApplicationSupportDirectory();
  return '${dir.path}/icost_data.key';
}

Future<String?> writeExportFile(String name, String text) async {
  final dir = await getApplicationDocumentsDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsString(text, flush: true);
  return f.path;
}

Future<String?> writeExportBytes(String name, List<int> bytes) async {
  final dir = await getApplicationDocumentsDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}
