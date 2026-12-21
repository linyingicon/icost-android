import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/credit_cards/domain/entities/rc_rewards.dart';
import 'package:youshu_app/data/datasources/store.dart';

Store _store() => Store(IcostState.fromJson(
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pulse 奖赏钱积分', () {
    test('汇丰信用卡消费自动判断 Rewards 账户并折算积分', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.raw['rcAccountId'], 'rc');
      expect(r.raw['rcBasePoints'], 4);
      expect(r.raw['rcChoicePoints'], 20, reason: '海外及内地类别 5X');
      expect(r.raw['rcMainlandPoints'], 20, reason: '人民币交易额外 2%');
      expect(r.rcPoints, 44);
      expect(r.rcStatus, 'pending');
      expect(r.rcPostDate, '', reason: '不设自动到账日，改为手动点到账');
    });

    test('积分改为手动点到账：不自动入账，点到账后才加 Rewards 余额', () {
      final s = _store();
      final before = s.account('rc')!.balance;
      final r = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(s.account('rc')!.balance, before, reason: '未到账不加余额');
      // 无到账日期的记录不再自动入账
      expect(s.postPendingRcPoints(at: DateTime(2026, 12, 20)), 0);
      expect(s.account('rc')!.balance, before);
      // 手动点到账
      expect(s.postRcPointsNow('${r.raw['id']}'), isTrue);
      expect(s.account('rc')!.balance, before + 44);
    });

    test('规则调整后重算待入账积分：最红与内地同为 2%', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 4915,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2026-12-04T21:53',
      });
      // 模拟旧版本「5X 基础积分」写入的结果
      r.raw['rcBasePoints'] = 19;
      r.raw['rcChoicePoints'] = 95;
      r.raw['rcMainlandPoints'] = 98.3;
      r.raw['rcPoints'] = 212.3;

      s.recomputePendingRcPoints();

      expect(r.raw['rcChoicePoints'], closeTo(98.3, 0.001));
      expect(r.raw['rcMainlandPoints'], closeTo(98.3, 0.001));
      expect(r.raw['rcPoints'], closeTo(215.6, 0.001));
    });

    test('向下取整的零头单独留存', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 1200,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.raw['rcBasePoints'], 4);
      expect(r.raw['rcChoicePoints'], 24, reason: '1200 × 2%');
      expect(r.rcRemainder, 200, reason: '1200 - 4×250');
      expect(r.rcPoints, 88, reason: '4 基础 + 24 最红 + 24 内地 + 36 餐饮 3%');
    });

    test('内地餐饮额外 3%：当月满 1200 才触发，每月上限 80 分', () {
      final s = _store();
      final a = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(a.raw['rcDiningPoints'], 60);
      final b = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-02T10:00',
      });
      expect(b.raw['rcDiningPoints'], 20, reason: '当月 80 分上限剩余 20');
      final c = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'date': '2026-12-03T10:00',
      });
      expect(c.raw['rcDiningPoints'], 0, reason: '非餐饮不享受 3%');
    });

    test('最红自主奖赏每年首 HK\$100,000 签账封顶', () {
      final s = _store();
      final a = s.addRecord({
        'type': 'expense',
        'amount': 100000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2026-12-01T10:00',
      });
      expect(a.raw['rcChoicePoints'], 2000, reason: '100,000 × 2%');
      expect(a.raw['rcChoiceEligible'], 100000);
      final b = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2026-12-02T10:00',
      });
      expect(b.raw['rcChoicePoints'], 0, reason: '年度额度已用完');
      expect(b.raw['rcChoiceEligible'], 1000);
      expect(b.rcPoints, 4, reason: '最红与内地半年额度均已用完，只剩基础 4');
    });

    test('内地/澳门加码每半年首 HK\$80,000 封顶，下半年重新计算', () {
      final s = _store();
      final a = s.addRecord({
        'type': 'expense',
        'amount': 80000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2026-12-01T10:00',
      });
      expect(a.raw['rcMainlandPoints'], 1600, reason: '80,000 × 2%');
      final b = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2026-12-02T10:00',
      });
      expect(b.raw['rcMainlandPoints'], 0, reason: '本半年额度已用完');
      // 2027 年起改走「特别奖赏」：须登记，先满 ¥3,000 后超出部分 2.6%
      s.account('rc')!.raw['rcMainland2027RegDate'] = '2026-12-20';
      final c = s.addRecord({
        'type': 'expense',
        'amount': 4000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'channel': 'applepay',
        'date': '2027-01-05T10:00',
      });
      expect(c.raw['rcMainlandPoints'], 26,
          reason: '2027 特别奖赏：先满 ¥3,000，超出 1,000 × 2.6%');
    });

    test('内地 2% 只认移动支付，线下刷卡不享', () {
      final s = _store();
      final qr = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'date': '2026-12-01T10:00',
        'channel': 'wechat_alipay',
      });
      expect(qr.raw['rcMainlandPoints'], 40);

      final s2 = _store();
      final card = s2.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'date': '2026-12-01T10:00',
        'channel': 'card',
      });
      expect(card.raw['rcMainlandPoints'], 0, reason: '线下刷卡没有额外 2%');
      expect(card.raw['rcMainlandEligible'], 0);
      expect(card.rcPoints, 48, reason: '基础 8 + 最红 40');
      expect(card.rcRate, 2.4, reason: '刷卡只有基础 0.4 + 最红 2.0');
      expect(qr.rcRate, 4.4, reason: '移动支付叠加内地 2%');
    });

    test('人民币与港币积分分别进入 CN RC / HK RC 子账户', () {
      final s = _store();
      final cny = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      final hkd = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'HKD',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T11:00',
      });
      expect(cny.rcSubCurrency, 'CNY');
      expect(hkd.rcSubCurrency, 'HKD');
      expect(hkd.rcPoints, 4, reason: '港币本地消费只算基础 0.4%');
      // 手动点到账（新规则：不自动入账）
      s.postRcPointsNow('${cny.raw['id']}');
      s.postRcPointsNow('${hkd.raw['id']}');
      final subs = s.accSubs(s.account('rc')!);
      expect(subs.firstWhere((x) => x.code == 'CNY').balance, 1324);
      expect(subs.firstWhere((x) => x.code == 'HKD').balance, 4);
    });

    test('周末消费顺延到下一个工作日再加一天', () {
      expect(rcPostDay(DateTime(2026, 12, 4)), '2026-12-07',
          reason: '周五消费下周一入账');
      expect(rcPostDay(DateTime(2026, 12, 5)), '2026-12-08',
          reason: '周六消费周一再加一天');
      expect(rcPostDay(DateTime(2026, 12, 6)), '2026-12-08', reason: '周日同为下周二');
    });

    test('汇丰储蓄卡不计算积分，只有信用卡才算', () {
      final s = _store();
      final fund = s.addAccount({
        'name': '汇丰储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 0,
        'region': 'hk',
      });
      final r = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': fund.id,
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.rcPoints, 0);
      expect(r.raw['rcAccountId'], null);
    });

    test('非汇丰信用卡、无 Rewards 账户时不计算积分', () {
      final s = _store();
      final r = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'cmb',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(r.rcPoints, 0);
      final credit = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(credit.rcPoints, greaterThan(0));
      s.state.raw['accounts'] = [
        for (final a in s.state.accounts)
          if (a.type != 'rc') a.raw,
      ];
      final noRc = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      expect(noRc.rcPoints, 0);
    });

    test('渠道标签与支付渠道一一对应，微信与支付宝合并', () {
      final s = _store();
      expect(s.channelFromTagIds(const []), '');
      final t = s.ensureChannelTag('wechat_alipay')!;
      expect(t.name, '微信/支付宝');
      expect(s.ensureChannelTag('wechat_alipay')!.id, t.id,
          reason: '重复调用不重复建标签');
      expect(s.channelFromTagIds([t.id]), 'wechat_alipay');
      expect(Store.channelOfTagName('线下刷卡'), 'card');
      expect(Store.channelOfTagName('普通标签'), '');
      expect(s.channelTagIds(), {t.id});
    });

    test('按渠道标签记的账单按移动支付算 4.4%', () {
      final s = _store();
      final tag = s.ensureChannelTag('wechat_alipay')!;
      final channel = s.channelFromTagIds([tag.id]);
      final r = s.addRecord({
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'shopping',
        'date': '2026-12-01T10:00',
        'channel': channel,
        'tagIds': [tag.id],
      });
      expect(r.raw['rcMainlandPoints'], 40, reason: '移动支付才有内地 2%');
      expect(r.rcRate, 4.4);
      expect(r.tagIds, contains(tag.id));
    });

    test('编辑已入账账单：到账额跟随重算后的整数积分，删除则扣回', () {
      final s = _store();
      final before = s.account('rc')!.balance;
      final r = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      });
      s.postRcPointsNow('${r.raw['id']}');
      final edited = s.updateRecord(r.id, {
        'type': 'expense',
        'amount': 2000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-01T10:00',
      })!;
      expect(edited.rcPoints, 148, reason: '2000 元餐饮含 3% 加码');
      // 到账额必须跟着重算后的整数积分走：否则金额改了、总分变了，
      // 到账还停在旧值，界面就会出现「预计 148 / 已入 44」这种半截状态。
      expect(edited.rcArrivedPoints, 148, reason: '到账额自动对齐到整数积分');
      expect(edited.rcStatus, 'posted', reason: '改完仍是已到账');
      expect(s.account('rc')!.balance, before + 148,
          reason: '差额 104 分直接补进积分余额');
      final logs = edited.rcPostLogs;
      expect(logs.length, 2, reason: '原到账 + 一条差额更正');
      expect(logs.last['adjust'], isTrue);
      expect((logs.last['points'] as num).toDouble(), closeTo(104, 0.001));
      s.deleteRecord(r.id);
      expect(s.account('rc')!.balance, before, reason: '删除账单后该笔已到账积分全部扣回');
    });

    test('合计取整：4940 元 Apple Pay 餐饮只入账整数分，零头结转下一笔', () {
      final s = _store();
      final before = s.account('rc')!.balance;
      final r = s.addRecord({
        'type': 'expense',
        'amount': 4940,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'channel': 'applepay',
        'date': '2026-12-07T12:30',
      });
      // 基础 4940*0.4% = 19.76，最红 2% = 98.8，内地 2% = 98.8，餐饮 3% 满 80 封顶
      expect(r.rcPoints, closeTo(296.6, 0.01), reason: '精确积分保留小数，用于结转');
      expect(r.rcPostPoints, 296, reason: '入账只认整数：合计向下取整');
      expect(r.rcFracOut, closeTo(0.6, 0.01), reason: '0.6 分零头结转下一笔');
      expect(s.postRcPointsNow('${r.raw['id']}'), isTrue);
      expect(s.account('rc')!.balance, before + 296, reason: '余额永远只加整数分');
      final r2 = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'date': '2026-12-08T09:00',
      });
      expect(r2.rcFracIn, closeTo(0.6, 0.01), reason: '继承上一笔 0.6 分');
      // 44 + 0.6 = 44.6 → 入账 44，剩余 0.6 继续结转
      expect(r2.rcPoints, closeTo(44.6, 0.01));
      expect(r2.rcPostPoints, 44);
      expect(r2.rcFracOut, closeTo(0.6, 0.01));
    });

    test('小数零头跨笔补齐：0.6 分零头遇到 11.4 分拼成 12 分入账', () {
      final s = _store();
      final before = s.account('rc')!.balance;
      final a = s.addRecord({
        'type': 'expense',
        'amount': 4940,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'channel': 'applepay',
        'date': '2026-12-01T10:00',
      });
      expect(a.rcPostPoints, 296);
      expect(a.rcFracOut, closeTo(0.6, 0.01));
      final b = s.addRecord({
        'type': 'expense',
        'amount': 260,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'channel': 'applepay',
        'date': '2026-12-02T10:00',
      });
      // 260: 基础 1 + 最红 5.2 + 内地 5.2 = 11.4；11.4 + 0.6 = 12.0
      expect(b.rcFracIn, closeTo(0.6, 0.01));
      expect(b.rcPoints, closeTo(12.0, 0.01), reason: '零头补齐成整数');
      expect(b.rcPostPoints, 12);
      expect(b.rcFracOut, closeTo(0, 0.01));
      expect(s.postRcPointsNow('${a.raw['id']}'), isTrue);
      expect(s.postRcPointsNow('${b.raw['id']}'), isTrue);
      expect(s.account('rc')!.balance, before + 308, reason: '296 + 12');
    });
  });

  group('RC 积分到账口径', () {
    Record add4940(Store s) => s.addRecord({
          'type': 'expense',
          'amount': 4940,
          'currency': 'CNY',
          'accountId': 'pulse',
          'catId': 'food',
          'channel': 'applepay',
          'date': '2026-12-07T22:37',
        });

    test('旧数据里的小数到账自动对齐：215.6 → 296，零头 0.6 结转下笔', () {
      final s = _store();
      final before = s.account('rc')!.balance;
      final r = add4940(s);
      expect(r.rcPoints, closeTo(296.6, 0.01));
      expect(r.rcPostPoints, 296);
      // 先按整数正常入账，再把数据改回旧版本留下的脏状态：
      // 精确值 215.6 直接入账、随后被抹零成 215，总分却已经重算成 296.6。
      s.postRcPointsNow('${r.raw['id']}');
      s.setRcArrivedPoints(r.id, 215);
      r.raw['rcArrivedPoints'] = 215.6;
      r.raw['rcPostLogs'] = [
        {'at': '2026-12-07', 'points': 215.6},
        {'at': '2026-12-07T22:37', 'points': -0.6, 'adjust': true, 'to': 215},
      ];
      r.raw.remove('rcArrivedAuto'); // 旧数据没有「人工改过」标记
      expect((r.rcArrivedPoints - r.rcPostPoints).abs() > 0.01, isTrue);
      // 启动迁移：到账额整数化 + 跟随总分对齐
      s.normalizeRulesToCurrent();
      expect(r.rcArrivedPoints, 296, reason: '到账额跟上 296.6 向下取整');
      expect(r.rcStatus, 'posted');
      expect(s.account('rc')!.balance, before + 296, reason: '余额与到账额一致');
      final logs = r.rcPostLogs;
      num sum = 0;
      for (final l in logs) {
        sum += num.tryParse('${l['points']}') ?? 0;
      }
      expect(sum, closeTo(296, 0.001), reason: '明细合计 == 已到账');
      expect(logs.first['points'], closeTo(215, 0.001),
          reason: '215.6 + (-0.6) 合并成一条 215，明细不再有半截分');
      expect(logs.last['adjust'], isTrue);
      expect((logs.last['points'] as num).toDouble(), closeTo(81, 0.001),
          reason: '215 → 296 的 81 分补一条「更正」，可核对');
      // 幂等：再跑一次不会又加一遍
      final balance = s.account('rc')!.balance;
      s.normalizeRulesToCurrent();
      expect(s.account('rc')!.balance, balance);
      expect(r.rcArrivedPoints, 296);
    });

    test('人工核对后的到账原样保留，不会被自动对齐改写', () {
      final s = _store();
      final r = add4940(s);
      // 平台只先到了一部分，用户手动登记 200
      expect(s.setRcArrivedPoints(r.id, 200), isTrue);
      expect(r.rcArrivedPoints, 200);
      expect(r.rcStatus, 'pending');
      s.normalizeRulesToCurrent();
      expect(r.rcArrivedPoints, 200, reason: '人工分批到账不被自动改写');
      expect(r.rcStatus, 'pending');
      // 用户按平台账单改成 217.36（平台口径与 App 预估不同）也照记
      expect(s.setRcArrivedPoints(r.id, 217.36), isTrue);
      expect(r.rcArrivedPoints, closeTo(217.36, 1e-9));
      expect(r.rcStatus, 'pending');
    });

    test('流水行保留精确值，可入账单独按整数给出', () {
      final s = _store();
      final r = add4940(s);
      final display = s.state.records
          .firstWhere((x) => '${x.raw['rcCreditOf'] ?? ''}' == r.id);
      expect(display.raw['amount'], closeTo(296.6, 0.001), reason: '行金额是精确积分');
      expect(display.raw['rcExpectedPoints'], 296, reason: '可入账 = 精确积分向下取整');
    });

    test('全部到账后零头仍留给下一笔，不重复计分', () {
      final s = _store();
      final a = add4940(s);
      s.postRcPointsNow('${a.raw['id']}');
      expect(a.rcStatus, 'posted');
      expect(a.rcFracOut, closeTo(0.6, 0.01), reason: '0.6 分零头结转');
      final b = s.addRecord({
        'type': 'expense',
        'amount': 1000,
        'currency': 'CNY',
        'accountId': 'pulse',
        'catId': 'food',
        'channel': 'applepay',
        'date': '2026-12-08T09:00',
      });
      expect(b.rcFracIn, closeTo(0.6, 0.01));
      expect(b.rcPoints, closeTo(44.6, 0.01), reason: '44 + 0.6');
      expect(b.rcPostPoints, 44);
    });
  });
}
