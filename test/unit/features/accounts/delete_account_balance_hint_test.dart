import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import '../../../source_reader.dart';

/// 删除有余额账户：余额不再是删除障碍，且删除弹窗必须明确告知
/// 「余额将一并移除」，避免用户以为钱还在、净资产凭空少一笔。
void main() {
  test('store 不再拦截有余额账户', () {
    final src =
        File('lib/data/datasources/store_accounts.dart').readAsStringSync();
    expect(src, isNot(contains('请先转出或对账清零')),
        reason: 'deleteAccount 不应再因余额拒绝删除');
  });

  test('删除弹窗提示余额将一并移除', () {
    final src = readDartWithParts(
        'lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(src, contains('余额 \$balText 将一并移除'), reason: '无账单分支的确认弹窗应提示余额随账户移除');
    expect(src, contains('，余额 \$balText 将一并移除'),
        reason: '有账单分支的选择弹窗应提示余额随账户移除');
  });
}
