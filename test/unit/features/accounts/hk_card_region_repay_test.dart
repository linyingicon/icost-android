import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/accounts/presentation/pages/bank_picker_page.dart';
import 'package:youshu_app/features/credit_cards/presentation/widgets/quick_repay.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('含内地关键词的香港银行地区识别（还款候选修复）', () {
    test('regionByName：建行亚洲/中信(国际)/平安数字 是香港，内地关键词卡仍是内地', () {
      final c = _c();
      final s = c.store!;
      // 名称撞了内地关键词的香港银行，必须先命中香港模式
      expect(s.regionByName('建行亚洲信用卡'), 'hk');
      expect(s.regionByName('建行亚洲 港币卡'), 'hk');
      expect(s.regionByName('建设银行(亚洲)信用卡'), 'hk');
      expect(s.regionByName('建亚信用卡'), 'hk');
      expect(s.regionByName('CCB Asia Credit Card'), 'hk');
      expect(s.regionByName('中信银行(国际)信用卡'), 'hk');
      expect(s.regionByName('信银国际'), 'hk');
      expect(s.regionByName('平安数字银行'), 'hk');
      // 真正的内地银行不受影响
      expect(s.regionByName('建设银行信用卡'), 'cn');
      expect(s.regionByName('建行储蓄卡'), 'cn');
      expect(s.regionByName('中信银行信用卡'), 'cn');
      expect(s.regionByName('平安银行储蓄卡'), 'cn');
    });

    test('regionOf：历史数据里 region 误存 cn 的建行亚洲卡，按名称自愈为 hk', () {
      final c = _c();
      final s = c.store!;
      final a = s.addAccount({
        'name': '建行亚洲信用卡',
        'type': 'credit',
        'currency': 'HKD',
        'balance': -1200,
        // 模拟旧版本 bug 落库的错误地区
        'region': 'cn',
        'subs': [
          {'code': 'HKD', 'balance': -1200.0},
        ],
      });
      expect(a.raw['region'], 'cn');
      // 运行时按名称重算：识别为香港卡，不需要迁移旧数据
      expect(s.regionOf(a), 'hk');
    });

    test('还款候选：建行亚洲信用卡（HKD 账单）可选香港储蓄卡的港币账户', () {
      final c = _c();
      final s = c.store!;
      final card = s.addAccount({
        'name': '建行亚洲信用卡',
        'type': 'credit',
        'currency': 'HKD',
        'balance': -800,
        'subs': [
          {'code': 'HKD', 'balance': -800.0},
        ],
      });
      final hkSavings = s.addAccount({
        'name': '香港储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 5000,
        'region': 'hk',
        'multiCur': true,
        'subs': [
          {'code': 'CNY', 'balance': 5000.0},
          {'code': 'HKD', 'balance': 3000.0},
        ],
      });
      final cnSavings = s.addAccount({
        'name': '内地储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 9000,
        'subs': [
          {'code': 'CNY', 'balance': 9000.0},
        ],
      });

      final candidates = repayAccountCandidates(s, s.account(card.id)!, 'HKD');
      final ids = [for (final a in candidates) a.id];
      expect(ids, contains(hkSavings.id), reason: '香港储蓄卡有港币子账户，必须能作为港币还款转出账户');
      expect(ids, isNot(contains(cnSavings.id)),
          reason: '内地储蓄卡没有港币子账户，不应出现在港币还款候选里');
      expect(s.regionOf(s.account(card.id)!), 'hk');
    });

    test('还款候选：内地信用卡还款不受影响（只能用内地储蓄卡）', () {
      final c = _c();
      final s = c.store!;
      final card = s.addAccount({
        'name': '建设银行信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -500,
        'subs': [
          {'code': 'CNY', 'balance': -500.0},
        ],
      });
      final hkSavings = s.addAccount({
        'name': '香港储蓄卡',
        'type': 'fund',
        'currency': 'HKD',
        'balance': 3000,
        'region': 'hk',
        'subs': [
          {'code': 'HKD', 'balance': 3000.0},
          {'code': 'CNY', 'balance': 1000.0},
        ],
      });
      final cnSavings = s.addAccount({
        'name': '内地储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 9000,
        'subs': [
          {'code': 'CNY', 'balance': 9000.0},
        ],
      });
      final candidates = repayAccountCandidates(s, s.account(card.id)!, 'CNY');
      final ids = [for (final a in candidates) a.id];
      expect(ids, contains(cnSavings.id));
      expect(ids, isNot(contains(hkSavings.id)), reason: '内地信用卡仍不能拿香港储蓄卡还款');
    });
  });

  group('全部银行预设 × 名称地区识别对齐（防止同类误判回归）', () {
    // 复现保存时口径：finalRegion = regionByName(账户名) ?? 选卡时的预设 region。
    // 任一预设推导结果与预设地区不一致，即代表该银行会被存错地区，
    // 进而导致还款/分期/返现/跨境换算的地区过滤全部走错。
    String derivedRegion(String name, String presetRegion) =>
        _c().store!.regionByName(name) ?? presetRegion;

    test('每个香港预设按名称推导都必须仍是香港（含名称撞内地关键词的银行）', () {
      for (final b in kBanks.where((x) => x.isHk)) {
        final derived = derivedRegion(b.name, b.region);
        expect(derived, 'hk',
            reason: '香港银行「${b.name}」名称识别结果为 $derived，'
                '会被存成内地卡导致港币还款选不了香港储蓄卡');
      }
    });

    test('每个内地预设按名称推导都必须仍是内地（不得被香港关键词抢先命中）', () {
      for (final b in kBanks.where((x) => !x.isHk)) {
        final derived = derivedRegion(b.name, b.region);
        expect(derived, 'cn',
            reason: '内地银行「${b.name}」名称识别结果为 $derived，'
                '会被存成香港卡导致多币种/还款候选异常');
      }
    });

    test('无括号简写名也不误判：建行亚洲/中信(国际) 常见称呼', () {
      final s = _c().store!;
      for (final n in [
        '建行亚洲卡',
        '建亚信用卡',
        '建行亚洲 港币账户',
        '建設銀行(亞洲)',
        '信银国际信用卡',
        '平安数字银行储蓄卡',
        '平安壹账通银行',
      ]) {
        expect(s.regionByName(n), 'hk', reason: '$n 应识别为香港');
      }
      for (final n in ['建行', '建行卡', '中信卡', '平安卡', '平安储蓄卡']) {
        expect(s.regionByName(n), 'cn', reason: '$n 应识别为内地');
      }
    });

    test('双区银行的内地实体：汇丰/花旗/渣打/星展/东亚/恒生银行(中国) 是内地', () {
      final s = _c().store!;
      for (final n in [
        '汇丰银行(中国)储蓄卡',
        '汇丰银行(中国)信用卡',
        '滙豐銀行(中國)',
        '花旗银行(中国)卡',
        '渣打银行(中国)卡',
        '星展银行(中国)卡',
        '东亚银行(中国)卡',
        '恒生银行(中国)卡',
        'HSBC China',
      ]) {
        expect(s.regionByName(n), 'cn', reason: '$n 应识别为内地');
        expect(s.regionByName(n), isNot('hk'), reason: '$n 不得被香港关键词抢先');
      }
      // 对应的香港实体不受影响
      for (final n in ['汇丰银行(香港)储蓄卡', '花旗银行(香港)卡', '渣打银行(香港)卡']) {
        expect(s.regionByName(n), 'hk', reason: '$n 应识别为香港');
      }
    });

    test('内地子公司实体还款候选：汇丰银行(中国)信用卡只能用内地储蓄卡', () {
      final c = _c();
      final s = c.store!;
      final card = s.addAccount({
        'name': '汇丰银行(中国)信用卡',
        'type': 'credit',
        'currency': 'CNY',
        'balance': -300,
        'subs': [
          {'code': 'CNY', 'balance': -300.0},
        ],
      });
      final hkSavings = s.addAccount({
        'name': '汇丰银行(香港)储蓄卡',
        'type': 'fund',
        'currency': 'HKD',
        'balance': 2000,
        'region': 'hk',
        'multiCur': true,
        'subs': [
          {'code': 'HKD', 'balance': 2000.0},
          {'code': 'CNY', 'balance': 500.0},
        ],
      });
      final cnSavings = s.addAccount({
        'name': '内地储蓄卡',
        'type': 'fund',
        'currency': 'CNY',
        'balance': 8000,
        'subs': [
          {'code': 'CNY', 'balance': 8000.0},
        ],
      });
      expect(s.regionOf(s.account(card.id)!), 'cn');
      final candidates = repayAccountCandidates(s, s.account(card.id)!, 'CNY');
      final ids = [for (final a in candidates) a.id];
      expect(ids, contains(cnSavings.id));
      expect(ids, isNot(contains(hkSavings.id)),
          reason: '汇丰(中国)信用卡是内地卡，不能拿香港储蓄卡还款');
    });
  });
}
