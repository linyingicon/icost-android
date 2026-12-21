import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 取两个 CNY 的 fund 账户做同币种转账，避免汇率干扰
  Map<String, dynamic> _pair(Store s) {
    final funds = s.state.accounts.where((a) => a.type == 'fund').toList();
    final cny = funds.where((a) => s.accMain(a) == 'CNY').toList();
    final from = cny.isNotEmpty ? cny[0] : funds[0];
    final to = (cny.isNotEmpty ? cny : funds)
        .firstWhere((a) => a.id != from.id, orElse: () => funds[1]);
    return {'from': from, 'to': to};
  }

  Record _transfer(Store s, Account from, Account to,
      {required String feeSide, required String discountSide}) {
    return s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': from.id,
      'toAccountId': to.id,
      'toCurrency': 'CNY',
      'date': '2026-12-02T10:00',
      'fee': 3,
      'discount': 8,
      'feeSide': feeSide,
      'discountSide': discountSide,
    });
  }

  test('手续费记转出、优惠记转入：转出多扣手续费，转入多收优惠', () {
    final s = _c().store!;
    final p = _pair(s);
    final Account from = p['from'], to = p['to'];
    final fromBefore = s.accTotalIn(from, s.accMain(from));
    final toBefore = s.accTotalIn(to, s.accMain(to));

    final rec = _transfer(s, from, to, feeSide: 'from', discountSide: 'to');

    // 转出 100 + 手续费 3（记转出），优惠记转入不影响转出 → 扣 103
    expect(
        s.accTotalIn(from, s.accMain(from)), closeTo(fromBefore - 103, 0.001));
    // 转入 100 + 优惠 8（记转入），手续费记转出不影响转入 → 收 108
    expect(s.accTotalIn(to, s.accMain(to)), closeTo(toBefore + 108, 0.001));
    expect(rec.raw['toAmount'], closeTo(108, 0.001));
    expect(rec.raw['feeSide'], 'from');
    expect(rec.raw['discountSide'], 'to');
  });

  test('手续费记转入、优惠记转出：转出少扣优惠，转入少收手续费', () {
    final s = _c().store!;
    final p = _pair(s);
    final Account from = p['from'], to = p['to'];
    final fromBefore = s.accTotalIn(from, s.accMain(from));
    final toBefore = s.accTotalIn(to, s.accMain(to));

    final rec = _transfer(s, from, to, feeSide: 'to', discountSide: 'from');

    // 转出 100 - 优惠 8（记转出）→ 扣 92
    expect(
        s.accTotalIn(from, s.accMain(from)), closeTo(fromBefore - 92, 0.001));
    // 转入 100 - 手续费 3（记转入）→ 收 97
    expect(s.accTotalIn(to, s.accMain(to)), closeTo(toBefore + 97, 0.001));
    expect(rec.raw['toAmount'], closeTo(97, 0.001));
  });

  test('拆账账单按各自 side 挂到对应卡，且不动余额', () {
    final s = _c().store!;
    final p = _pair(s);
    final Account from = p['from'], to = p['to'];
    final fromBefore = s.accTotalIn(from, s.accMain(from));
    final toBefore = s.accTotalIn(to, s.accMain(to));

    final rec = _transfer(s, from, to, feeSide: 'from', discountSide: 'to');

    final extras =
        s.state.records.where((r) => r.companionOf == rec.id).toList();
    final fee = extras.firstWhere((e) => e.note == '手续费');
    final disc = extras.firstWhere((e) => e.note == '优惠');
    expect(fee.accountId, from.id, reason: '手续费账单挂转出卡');
    expect(disc.accountId, to.id, reason: '优惠账单挂转入卡');
    expect(fee.raw['noBalance'], true, reason: '独立账单不改余额，避免重复扣减');
    expect(disc.raw['noBalance'], true);

    // 独立账单不动余额：验证余额只被主单公式改了一次
    expect(
        s.accTotalIn(from, s.accMain(from)), closeTo(fromBefore - 103, 0.001));
    expect(s.accTotalIn(to, s.accMain(to)), closeTo(toBefore + 108, 0.001));
  });

  test('老数据只传 feeSide：优惠默认跟随手续费口径', () {
    final s = _c().store!;
    final p = _pair(s);
    final Account from = p['from'], to = p['to'];
    final fromBefore = s.accTotalIn(from, s.accMain(from));
    final toBefore = s.accTotalIn(to, s.accMain(to));

    final rec = s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': from.id,
      'toAccountId': to.id,
      'toCurrency': 'CNY',
      'date': '2026-12-02T10:00',
      'fee': 3,
      'discount': 8,
      'feeSide': 'from',
    });
    expect(rec.raw['discountSide'], 'from', reason: '缺省跟随 feeSide');
    // 都记转出：转出 100+3-8=95，转入 100
    expect(
        s.accTotalIn(from, s.accMain(from)), closeTo(fromBefore - 95, 0.001));
    expect(s.accTotalIn(to, s.accMain(to)), closeTo(toBefore + 100, 0.001));
  });

  test('跨币种转账：手续费/优惠币种跟随各自归属卡片，而非都用转出卡', () {
    final s = _c().store!;
    final from = s.account('alipay')!; // CNY
    final to = s.account('paypal')!; // USD
    final rec = s.addRecord({
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': from.id,
      'toAccountId': to.id,
      'toCurrency': 'USD',
      'date': '2026-12-02T10:00',
      'fee': 3,
      'discount': 8,
      'feeSide': 'to', // 手续费记转入卡（USD）
      'discountSide': 'from', // 优惠记转出卡（CNY）
    });
    final extras =
        s.state.records.where((r) => r.companionOf == rec.id).toList();
    final fee = extras.firstWhere((e) => e.note == '手续费');
    final disc = extras.firstWhere((e) => e.note == '优惠');
    expect(fee.accountId, to.id);
    expect(fee.raw['currency'], 'USD', reason: '手续费记转入卡，币种随转入卡 USD');
    expect(disc.accountId, from.id);
    expect(disc.raw['currency'], 'CNY', reason: '优惠记转出卡，币种随转出卡 CNY');
  });

  test('编辑转账：手续费与优惠 side 分别更新并保留', () {
    final s = _c().store!;
    final p = _pair(s);
    final Account from = p['from'], to = p['to'];
    final rec = _transfer(s, from, to, feeSide: 'from', discountSide: 'from');

    final updated = s.updateRecord(rec.id, {
      'type': 'transfer',
      'amount': 100,
      'currency': 'CNY',
      'accountId': from.id,
      'toAccountId': to.id,
      'toCurrency': 'CNY',
      'date': '2026-12-02T10:00',
      'fee': 3,
      'discount': 8,
      'feeSide': 'to',
      'discountSide': 'to',
    })!;
    expect(updated.raw['feeSide'], 'to');
    expect(updated.raw['discountSide'], 'to');
    expect(updated.raw['toAmount'], closeTo(105, 0.001),
        reason: '100 - 手续费 3 + 优惠 8');
  });
}
