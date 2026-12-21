import 'dart:io';

/// 读取一个 Dart 源码文件，并递归展开它的 `part 'xxx.dart';` 指令，
/// 把主文件与所有 part 的内容拼成一份完整字符串。
///
/// 用途：白盒测试断言源码特征时，不应依赖「代码在哪个物理文件」——
/// 拆分巨型文件为 part 后，同样的代码可能挪到 part 文件里。
/// 用本函数读源码，重构拆分不会误伤此类断言。
String readDartWithParts(String path) {
  final file = File(path);
  if (!file.existsSync()) return '';
  final buffer = StringBuffer(file.readAsStringSync());
  final dir = file.parent.path;
  final seen = <String>{path};
  _expand(dir, file.readAsStringSync(), buffer, seen);
  return buffer.toString();
}

void _expand(
    String dir, String content, StringBuffer buffer, Set<String> seen) {
  final re = RegExp(r"^\s*part\s+'([^']+)';", multiLine: true);
  for (final m in re.allMatches(content)) {
    final rel = m.group(1)!;
    final p = '$dir${Platform.pathSeparator}$rel';
    if (!seen.add(p)) continue;
    final f = File(p);
    if (!f.existsSync()) continue;
    final text = f.readAsStringSync();
    buffer.writeln();
    buffer.write(text);
    _expand(dir, text, buffer, seen);
  }
}
