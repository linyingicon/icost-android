import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 正常加载成功是「正常状态」，不该往异常横幅字段 loadNote 里塞
/// 「本地数据 N 笔」这类统计信息——那会让账单页顶部误显示红色警告。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('正常加载成功分支不设置 loadNote 为统计文案', () {
    final src = File('lib/app/app_controller.dart').readAsStringSync();
    // 正常加载（非 .bak 恢复）时 loadNote 必须为 null，不能再写「本地数据 N 笔」
    expect(src, isNot(contains(": '本地数据 \${result.state!.records.length} 笔'")));
    expect(src, contains("loadNote = fromBackup"));
    expect(src, contains(': null;'));
  });

  test('app_shell 对「本地数据 N 笔」做防御性过滤', () {
    final src = File('lib/app/app_shell.dart').readAsStringSync();
    expect(src, contains("startsWith('本地数据 ')"));
    expect(src, contains("endsWith(' 笔')"));
  });
}
