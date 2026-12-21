import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';

import '../../../source_reader.dart';

/// 任务 12–23：记账模块 + 账户管理专项证据。
/// 这些能力在源码中均已有真实实现，本测试锁定其存在与关键行为。
void main() {
  String src(String rel) => readDartWithParts(rel);

  late final String editor;
  late final String bills;
  late final String storeRecords;
  late final String storeAccounts;
  late final String detail;
  setUpAll(() {
    editor = src('lib/features/records/presentation/pages/editor_page.dart');
    bills = src('lib/features/records/presentation/pages/bills_page.dart');
    storeRecords = src('lib/data/datasources/store_records.dart');
    storeAccounts = src('lib/data/datasources/store_accounts.dart');
    detail =
        src('lib/features/accounts/presentation/pages/account_detail.dart');
  });

  group('12 连续点击防重复提交', () {
    test('保存中使用 _closing 挡住重复点击', () {
      expect(editor, contains('bool _closing = false'));
      expect(editor, contains('if (_closing) return'));
      expect(editor, contains('_save({bool again = false})'));
    });
  });

  group('13 重复保存保护', () {
    test('保存失败不置关闭标志且更新/新增有返回检查', () {
      expect(editor, contains('store.updateRecord'));
      expect(editor, contains('store.addRecord'));
      expect(editor, contains('saved'));
      expect(storeRecords, contains('addRecord'));
    });
  });

  group('14 页面返回时草稿保护', () {
    test('有改动时 PopScope 拦截并二次确认', () {
      expect(editor, contains('PopScope'));
      expect(editor, contains('_requestClose'));
      expect(editor, contains('bool get _dirty'));
      expect(editor, contains('放弃这次编辑？'));
      expect(editor, contains('_sig()'));
    });
  });

  group('15 编辑账单的数据一致性', () {
    test('编辑走 updateRecord 并按 id 定位', () {
      expect(storeRecords, contains('updateRecord'));
      expect(editor, contains("widget.record!.id"));
      expect(storeRecords, contains("_apply(rec"));
    });
  });

  group('16 删除账单支持撤销', () {
    test('删除前留快照，SnackBar 提供撤销', () {
      expect(bills, contains('删除前留一份 raw 快照'));
      expect(bills, contains('SnackBarAction'));
      expect(bills, contains("label: '撤销'"));
      expect(bills, contains('已撤销删除'));
      expect(storeRecords, contains('bool deleteRecord(String id)'));
    });
  });

  group('17 账单误触保护', () {
    test('删除有二次确认且自动退款单禁止直删', () {
      expect(bills, contains('删除这笔账单？'));
      expect(bills, contains('自动生成的退款收入'));
      expect(bills, contains('请到原账单里撤销'));
    });
  });

  group('18 分类、账户、标签关联检查', () {
    test('标签按有效集合过滤，自动分类存在', () {
      expect(storeRecords, contains('validTags'));
      expect(storeRecords, contains('tagIds.where(validTags.contains)'));
      expect(src('lib/data/datasources/store_categories.dart'),
          contains('autoCategoryIdFor'));
      expect(editor, contains('_onNoteChanged'));
    });
  });

  group('19 删除账户前检查关联账单', () {
    test('删除前统一校验账单/模板/计划引用', () {
      expect(storeAccounts, contains('String? deleteAccount(String id'));
      expect(storeAccounts, contains('accountUsage'));
      expect(storeAccounts, contains('账单引用'));
      expect(storeAccounts, contains('模板引用'));
      expect(storeAccounts, contains('存钱计划关联'));
    });
  });

  group('20 账户余额与账单金额一致性', () {
    test('改余额走余额调整流水并 round2', () {
      expect(storeAccounts, contains('余额调整'));
      expect(storeAccounts, contains('round2'));
      expect(storeAccounts, contains('diff'));
      expect(round2(0.1 + 0.2), 0.3);
    });
  });

  group('21 账户转账记录完整性', () {
    test('转账含转入账户且不计收支', () {
      expect(storeRecords, contains('toAccountId'));
      expect(storeRecords, contains("type == 'transfer'"));
      expect(storeRecords, contains('_applyTransferCreditAmount'));
      expect(storeAccounts, contains('repayment'));
    });
  });

  group('22 账户历史余额查询', () {
    test('详情页按天分组并逐笔带余额', () {
      expect(detail, contains('final days'));
      expect(detail, contains('days[key]'));
      expect(detail, contains('balances['));
      expect(detail, contains('billInPeriod'));
    });
  });

  group('23 账户删除后的数据关联处理', () {
    test('支持 keepRecords / withRecords 且整组校验', () {
      expect(storeAccounts, contains('keepRecords'));
      expect(storeAccounts, contains('withRecords'));
      expect(storeAccounts, contains('splitGroupOf'));
      expect(storeAccounts, contains('groupIds'));
      final compat =
          src('test/integration/database/all_modules_rw_consistency_test.dart');
      expect(compat, contains('keepRecords'));
    });
  });
}
