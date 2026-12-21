import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 锁定版本号递增规则：
/// 三段式 X.Y.Z 每段 0-9，末位满 9 向前进一位，build 号固定 +1。
/// 直接在临时目录运行版本脚本，验证真实脚本行为。
/// Windows 走 bump_version.ps1，其余平台走 bump_version.sh。
void main() {
  final root = Directory.current.path;
  final scriptName =
      Platform.isWindows ? 'bump_version.ps1' : 'bump_version.sh';
  final script = File('$root/tool/$scriptName');

  late Directory tmp;

  setUp(() {
    expect(script.existsSync(), isTrue, reason: '应存在 tool/$scriptName');
    tmp = Directory.systemTemp.createTempSync('bump_rule_');
    Directory('${tmp.path}/tool').createSync();
    Directory('${tmp.path}/android').createSync();
    script.copySync('${tmp.path}/tool/$scriptName');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// 写入给定版本并运行脚本，返回新的 version 行内容。
  String bump(String version) {
    File('${tmp.path}/pubspec.yaml')
        .writeAsStringSync('name: t\nversion: $version\n');
    final name = version.split('+').first;
    final code = version.split('+').last;
    File('${tmp.path}/android/local.properties')
      ..writeAsStringSync('flutter.versionName=$name\n')
      ..writeAsStringSync('flutter.versionCode=$code\n', mode: FileMode.append);
    final result = Platform.isWindows
        ? Process.runSync('powershell.exe', [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            '${tmp.path}/tool/$scriptName'
          ])
        : Process.runSync('bash', ['${tmp.path}/tool/$scriptName']);
    expect(result.exitCode, 0, reason: 'bump 脚本应成功：${result.stderr}');
    final pub = File('${tmp.path}/pubspec.yaml').readAsStringSync();
    return RegExp(r'^version:\s*(\S+)', multiLine: true)
        .firstMatch(pub)!
        .group(1)!;
  }

  test('末位未到 9：末位 +1，build +1', () {
    expect(bump('1.2.5+148'), '1.2.6+149');
  });

  test('末位到 9：归 0 并向前进一位', () {
    expect(bump('1.2.9+148'), '1.3.0+149');
  });

  test('末位与中位都到 9：连续进位', () {
    expect(bump('1.9.9+148'), '2.0.0+149');
  });

  test('build 号独立递增，不受版本段进位影响', () {
    expect(bump('1.2.0+7'), '1.2.1+8');
  });
}
