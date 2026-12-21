import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';

Store _store({bool registered = true}) {
  final d = jsonDecode(File('test/fixtures/state.json').readAsStringSync())
      as Map<String, dynamic>;
  d['records'] = <Map<String, dynamic>>[];
  final s = Store(IcostState.fromJson(d));
  if (registered) {
    s.account('rc')!.raw['rcMainland2027RegDate'] = '2026-12-20';
  }
  return s;
}

Map<String, dynamic> _rec({
  required num amount,
  required String currency,
  required String date,
  String channel = 'applepay',
  String catId = 'shopping',
}) =>
    <String, dynamic>{
      'type': 'expense',
      'amount': amount,
      'currency': currency,
      'accountId': 'pulse',
      'catId': catId,
      'channel': channel,
      'date': date,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('汇丰 PULSE 2027 年奖赏规则（2027 特别奖赏）', () {
    test('比例 / 档位标题按年份切换：2026 加码 2%，2027 特别奖赏 2.6%', () {
      expect(
          rcMainlandRateForDate(DateTime(2026, 12, 31)), kRcMainlandRate2026);
      expect(rcMainlandRateForDate(DateTime(2027, 1, 1)), kRcMainlandRate2027);
      expect(rcMainlandRateForDate(DateTime(2028, 6, 1)), kRcMainlandRate2027);
      expect(rcMainlandRateForYear(2026), kRcMainlandRate2026);
      expect(rcMainlandRateForYear(2027), kRcMainlandRate2027);
      expect(rcRateText(kRcMainlandRate2026), '2');
      expect(rcRateText(kRcMainlandRate2027), '2.6');
      expect(rcMainlandTierTitle(2026), '内地 / 澳门加码 2%');
      expect(rcMainlandTierTitle(2027), '内地 / 澳门特别奖赏 2.6%');
    });

    test('2027 特别奖赏纯算法：月门槛 ¥3,000、超出部分 2.6%、月封顶 100 分', () {
      expect(
          rcMainland2027Points(eligible: 1000, usedEligible: 0, usedPoints: 0),
          0,
          reason: '未达 ¥3,000 门槛');
      expect(
          rcMainland2027Points(
              eligible: 1000, usedEligible: 2500, usedPoints: 0),
          closeTo(13, 1e-9),
          reason: '跨门槛后仅超出部分 500 × 2.6%');
      expect(
          rcMainland2027Points(
              eligible: 1000, usedEligible: 3000, usedPoints: 0),
          closeTo(26, 1e-9),
          reason: '已过门槛 1000 × 2.6%');
      expect(
          rcMainland2027Points(
              eligible: 5000, usedEligible: 3000, usedPoints: 0),
          100,
          reason: '5000 × 2.6% = 130，月封顶 100 分');
      expect(
          rcMainland2027Points(
              eligible: 1000, usedEligible: 8000, usedPoints: 100),
          0,
          reason: '本月 100 分上限已用完');
      expect(
          rcMainland2027Points(
              eligible: 1000, usedEligible: 3000, usedPoints: 90),
          closeTo(10, 1e-9),
          reason: '只剩 10 分上限');
    });

    test('渠道红线：2027 特别奖赏只认 Apple Pay / 银联二维码', () {
      expect(rcMainland2027ChannelOk('applepay'), isTrue);
      expect(rcMainland2027ChannelOk('unionpay_qr'), isTrue);
      expect(rcMainland2027ChannelOk('wechat_alipay'), isFalse);
      expect(rcMainland2027ChannelOk('card'), isFalse);
      expect(rcMainland2027ChannelOk(''), isFalse);
    });

    test('2026-12-31 仍按旧规 2% 加码（移动支付无门槛），合计 4.4%', () {
      final s = _store(registered: false);
      final r = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        channel: 'wechat_alipay',
        date: '2026-12-31T10:00',
      ));
      expect(r.raw['rcMainlandPoints'], 20);
      expect(r.raw['rcChoicePoints'], 20);
      expect(r.rcRate, 4.4);
    });

    test('2027 起未过月度门槛：特别奖赏为 0，只剩基础 + 最红 2.4%', () {
      final s = _store();
      final r = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        date: '2027-01-01T10:00',
      ));
      expect(r.raw['rcBasePoints'], 4);
      expect(r.raw['rcChoicePoints'], 20, reason: '最红自主奖赏 2% 不变');
      expect(r.raw['rcMainlandPoints'], 0, reason: '未满 ¥3,000 门槛');
      expect(r.raw['rcMainlandEligible'], 1000, reason: '合资格签账计入月门槛累计');
      expect(r.rcPoints, 24);
      expect(r.rcRate, 2.4);
    });

    test('2027 月度累计跨过 ¥3,000：仅超出部分按 2.6% 计分，边际合计 5%', () {
      final s = _store();
      final a = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        date: '2027-01-01T10:00',
      ));
      expect(a.raw['rcMainlandPoints'], 0);
      final b = s.addRecord(_rec(
        amount: 2500,
        currency: 'CNY',
        date: '2027-01-02T10:00',
      ));
      expect(b.raw['rcMainlandEligible'], 2500);
      expect(b.raw['rcMainlandPoints'], closeTo(13, 1e-9),
          reason: '累计 3500，超出 500 × 2.6% = 13');
      expect(b.raw['rcChoicePoints'], 50, reason: '最红 2% 不扣门槛');
      expect(b.raw['rcBasePoints'], 10, reason: '基础 0.4% 不扣门槛');
      expect(b.rcRate, 5.0, reason: '达标后边际 0.4 + 2.0 + 2.6 = 5.0%');
    });

    test('2027 特别奖赏每月封顶 100 分，达标后超出部分不再计分', () {
      final s = _store();
      final a = s.addRecord(_rec(
        amount: 3000,
        currency: 'CNY',
        date: '2027-01-05T10:00',
      ));
      expect(a.raw['rcMainlandPoints'], 0, reason: '刚好 ¥3,000，超出部分为 0');
      final b = s.addRecord(_rec(
        amount: 5000,
        currency: 'CNY',
        date: '2027-01-06T10:00',
      ));
      expect(b.raw['rcMainlandPoints'], 100,
          reason: '5000 × 2.6% = 130，封顶 100 分');
      final c = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        date: '2027-01-07T10:00',
      ));
      expect(c.raw['rcMainlandPoints'], 0, reason: '本月 100 分已拿满');
      num monthTotal = 0;
      for (final r in s.records) {
        if ('${r.raw['rcAccountId'] ?? ''}' == 'rc' &&
            r.date.startsWith('2027-01')) {
          monthTotal += num.tryParse('${r.raw['rcMainlandPoints'] ?? 0}') ?? 0;
        }
      }
      expect(monthTotal, 100);
    });

    test('2027 特别奖赏按历月重置：次月重新计算门槛与 100 分上限', () {
      final s = _store();
      s.addRecord(
          _rec(amount: 3000, currency: 'CNY', date: '2027-01-05T10:00'));
      final jan = s.addRecord(
          _rec(amount: 5000, currency: 'CNY', date: '2027-01-06T10:00'));
      expect(jan.raw['rcMainlandPoints'], 100);
      final feb1 = s.addRecord(
          _rec(amount: 3000, currency: 'CNY', date: '2027-02-01T10:00'));
      expect(feb1.raw['rcMainlandPoints'], 0, reason: '次月重新累计门槛');
      final feb2 = s.addRecord(
          _rec(amount: 1000, currency: 'CNY', date: '2027-02-02T10:00'));
      expect(feb2.raw['rcMainlandPoints'], 26, reason: '次月重新享有 100 分上限');
      expect(jan.raw['rcMainlandPoints'], 100, reason: '上月记录不受影响');
    });

    test('2027 特别奖赏需 Reward+ 登记：未登记不享，登记日前交易不算', () {
      final s = _store(registered: false);
      final before = s.addRecord(_rec(
        amount: 5000,
        currency: 'CNY',
        date: '2027-01-01T10:00',
      ));
      expect(before.raw['rcMainlandPoints'], 0, reason: '未登记不享 2.6%');
      expect(before.raw['rcMainlandEligible'], 0, reason: '未登记不计入门槛');
      expect(before.rcRate, 2.4);

      s.updateAccount('rc', {'rcMainland2027RegDate': '2027-01-10'});
      expect(before.raw['rcMainlandPoints'], 0, reason: '登记日前交易仍不算');
      expect(before.raw['rcMainlandEligible'], 0);

      final after1 = s.addRecord(_rec(
        amount: 3000,
        currency: 'CNY',
        date: '2027-01-11T10:00',
      ));
      expect(after1.raw['rcMainlandEligible'], 3000);
      expect(after1.raw['rcMainlandPoints'], 0, reason: '登记后刚好满门槛');
      final after2 = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        date: '2027-01-12T10:00',
      ));
      expect(after2.raw['rcMainlandPoints'], 26,
          reason: '登记后累计超 ¥3,000 的 1000 × 2.6%');
    });

    test('2027 渠道红线：微信/支付宝、线下刷卡、未填渠道均不计入门槛与 2.6%', () {
      for (final channel in ['wechat_alipay', 'card', '']) {
        final s = _store();
        final r = s.addRecord(_rec(
          amount: 5000,
          currency: 'CNY',
          channel: channel,
          date: '2027-01-05T10:00',
        ));
        expect(r.raw['rcMainlandPoints'], 0,
            reason: '渠道 "$channel" 不享 2027 特别奖赏');
        expect(r.raw['rcMainlandEligible'], 0,
            reason: '渠道 "$channel" 不计入 ¥3,000 门槛');
        expect(r.rcRate, 2.4);
      }
      for (final channel in ['applepay', 'unionpay_qr']) {
        final s = _store();
        final r = s.addRecord(_rec(
          amount: 4000,
          currency: 'CNY',
          channel: channel,
          date: '2027-01-05T10:00',
        ));
        expect(r.raw['rcMainlandPoints'], 26,
            reason: '渠道 "$channel" 合资格：超出 1000 × 2.6%');
      }
    });

    test('2027 澳门签账与港币本地签账区分：澳门币合资格，港币本地不享', () {
      final s = _store();
      final mo = s.addRecord(_rec(
        amount: 8000,
        currency: 'MOP',
        date: '2027-01-05T10:00',
      ));
      expect(mo.raw['rcMainlandEligible'], greaterThan(3000));
      expect(mo.raw['rcMainlandPoints'], greaterThan(0));
      expect(mo.rcRate, 5.0);

      final s2 = _store();
      final hk = s2.addRecord(_rec(
        amount: 5000,
        currency: 'HKD',
        date: '2027-01-05T10:00',
      ));
      expect(hk.raw['rcMainlandPoints'], 0);
      expect(hk.raw['rcMainlandEligible'], 0);
      expect(hk.rcRate, 0.4, reason: '港币本地签账只余基础 0.4%');
    });

    test('2027 内地餐饮 3% 先按原口径继续保留', () {
      final s = _store();
      final r = s.addRecord(_rec(
        amount: 2000,
        currency: 'CNY',
        catId: 'food',
        date: '2027-01-05T10:00',
      ));
      expect(r.raw['rcDiningPoints'], 60, reason: '2000 × 3%');
      expect(r.raw['rcMainlandPoints'], 0, reason: '2000 未满 ¥3,000 门槛');
    });

    test('编辑账单跨到 2027 年：按新登记 / 门槛规则重算特别奖赏', () {
      final s = _store();
      final r = s.addRecord(_rec(
        amount: 1000,
        currency: 'CNY',
        date: '2026-12-31T10:00',
      ));
      expect(r.raw['rcMainlandPoints'], 20, reason: '2026 旧规 2%');
      final edited = s.updateRecord(
          r.id,
          _rec(
            amount: 4000,
            currency: 'CNY',
            date: '2027-01-01T10:00',
          ))!;
      expect(edited.raw['rcMainlandPoints'], 26,
          reason: '2027 新规：超出 1000 × 2.6%');
      expect(edited.rcRate, 5.0);
    });

    test('账户 / 表单 / 明细页已接入 2027 特别奖赏规则（源码证据）', () {
      final detail =
          File('lib/features/accounts/presentation/pages/account_detail.dart')
              .readAsStringSync();
      expect(detail, contains('rcMainlandTierTitle'));
      expect(detail, contains('kRcMainland2027MonthlyCapPoints'));
      expect(detail, contains('未登记 Reward+'));
      final form =
          File('lib/features/accounts/presentation/pages/account_form.dart')
              .readAsStringSync();
      expect(form, contains('rcMainland2027RegDate'));
      expect(form, contains('已登记 2027 内地/澳门特别奖赏'));
      final storeSrc =
          File('lib/data/datasources/store_rc.dart').readAsStringSync();
      expect(storeSrc, contains('rcMainland2027Points'));
      expect(storeSrc, contains('_rcMonthPrecedingSum'));
      expect(storeSrc, contains('rcMainland2027ChannelOk'));
      final breakdown = File(
              'lib/features/benefits/presentation/pages/rc_reward_breakdown_page.dart')
          .readAsStringSync();
      expect(breakdown, contains('kRcMainland2027MonthlyThreshold'));
    });
  });
}
