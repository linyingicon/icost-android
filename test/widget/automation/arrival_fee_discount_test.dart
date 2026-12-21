import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/pages/record_detail_page.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 构造四类待到账主单，返回 id。fullArrive 为实际登记到账的调用。
  String _pendingMain(Store s, String kind) {
    final base = <String, dynamic>{
      'type': 'expense',
      'amount': 100,
      'currency': 'CNY',
      'catId': 'food',
      'accountId': 'cmb',
      'note': '到账带优惠手续费',
      'date': '2026-12-07T12:00',
      'fee': 0,
      'discount': 0,
      'tagIds': <String>[],
      'ledger': s.state.ledger,
      'excludeFromStats': false,
      'excludeFromBudget': false,
    };
    switch (kind) {
      case 'refund':
        base.addAll(
            {'refundStatus': 'pending', 'refundExpectedAt': '2026-12-20'});
        break;
      case 'claim':
        base.addAll({
          'claimStatus': 'pending',
          'claimExpectedAt': '2026-12-20',
          'claimAccountId': 'cmb'
        });
        break;
      case 'settlement':
        base.addAll(
            {'pendingSettlement': true, 'settlementExpectedAt': '2026-12-20'});
        break;
      case 'transfer':
        base.addAll({
          'type': 'transfer',
          'catId': 'transfer',
          'amount': 200,
          'toAccountId': 'hsbc',
          'toCurrency': 'HKD',
          'toAmount': 200,
          'pendingTransfer': true,
          'transferExpectedAt': '2026-12-20',
        });
        break;
    }
    final r = s.addRecord(base);
    return r.id;
  }

  void _fullArrive(Store s, String kind, String id) {
    switch (kind) {
      case 'refund':
        s.settleRefund(id, amount: null, accountId: 'cmb');
        break;
      case 'claim':
        s.settleClaim(id, amount: null, accountId: 'cmb');
        break;
      case 'settlement':
        s.confirmSettlementArrival(id, amount: null, accountId: 'cmb');
        break;
      case 'transfer':
        s.confirmTransferArrival(id, amount: null, accountId: 'hsbc');
        break;
    }
  }

  for (final kind in ['refund', 'claim', 'settlement', 'transfer']) {
    test('$kind 到账登记优惠/手续费：独立收支账单，进余额与统计', () {
      final s = _c().store!;
      final id = _pendingMain(s, kind);
      final destAcc = kind == 'transfer' ? 'hsbc' : 'cmb';
      final before = s.accSubs(s.account(destAcc)).first.balance.toDouble();

      _fullArrive(s, kind, id);
      // 到账本身会改余额，记录附加之前的余额
      final beforeExtra =
          s.accSubs(s.account(destAcc)).first.balance.toDouble();

      final added =
          s.addArrivalExtras(id, accountId: destAcc, discount: 8.8, fee: 2.2);
      expect(added, 2, reason: '$kind 应生成优惠 + 手续费两条');

      final extras = s.state.records
          .where((r) => r.companionOf == id && r.raw['arrivalExtra'] == true)
          .toList();
      expect(extras.length, 2);
      final disc = extras.firstWhere((r) => r.isDiscount);
      final fee = extras.firstWhere((r) => r.note == '手续费');
      expect(disc.type, 'income');
      expect(disc.amount, closeTo(8.8, 1e-9));
      expect(fee.type, 'expense');
      expect(fee.amount, closeTo(2.2, 1e-9));

      // 立即计入统计（即使主单理论上仍可能有未到账标记）
      expect(s.isUnarrived(disc), isFalse);
      expect(s.isUnarrived(fee), isFalse);
      final monthRecs = s.recordsForMonth('2026-12');
      final statIds = s.statRecords(monthRecs).map((r) => r.id).toSet();
      expect(statIds.contains(disc.id), isTrue);
      expect(statIds.contains(fee.id), isTrue);

      // 余额：优惠加回、手续费扣减，净 +6.6
      final after = s.accSubs(s.account(destAcc)).first.balance.toDouble();
      expect(after, closeTo(beforeExtra + 6.6, 1e-6));

      // 删除主单时级联删除两条附加账单
      s.deleteRecord(id);
      final left = s.state.records
          .where((r) => r.raw['arrivalExtra'] == true && r.companionOf == id)
          .toList();
      expect(left, isEmpty, reason: '$kind 删除主单应级联删除附加账单');
      expect(before, isA<num>());
    });
  }

  testWidgets('到账弹层提供优惠/手续费入口（四种账单详情）', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _c();
    final s = c.store!;
    var seq = 0;
    String addPending(Map<String, dynamic> extra) {
      final row = <String, dynamic>{
        'id': 'afd_${seq++}',
        'type': 'expense',
        'amount': 100.0,
        'currency': 'CNY',
        'catId': 'food',
        'accountId': 'cmb',
        'note': '待到账',
        'date': '2026-12-08T12:00',
        'photo': null,
        'fee': 0,
        'discount': 0,
        'tagIds': <String>[],
        'ledger': s.state.ledger,
        'excludeFromStats': false,
        'excludeFromBudget': false,
        ...extra,
      };
      (s.state.raw['records'] as List).insert(0, row);
      return '${row['id']}';
    }

    final ids = [
      addPending({'refundStatus': 'pending'}),
      addPending({'claimStatus': 'pending', 'claimAccountId': 'cmb'}),
      addPending({'pendingSettlement': true}),
      addPending({
        'type': 'transfer',
        'toAccountId': 'hsbc',
        'toCurrency': 'HKD',
        'toAmount': 200,
        'pendingTransfer': true,
      }),
    ];
    c.commit();

    for (final id in ids) {
      await tester.pumpWidget(MaterialApp(
        home: RecordDetailPage(controller: c, recordId: id),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await tester.tap(find.text('登记到账').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      expect(find.text('优惠（记收入）'), findsOneWidget, reason: '$id 到账弹层应有优惠入口');
      expect(find.text('手续费（记支出）'), findsOneWidget, reason: '$id 到账弹层应有手续费入口');
      // 关闭弹层，避免叠加
      await tester.tap(find.text('确定').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });
}
