import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/features/investments/data/stock.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/records/presentation/widgets/record_face.dart';

Store _store() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  return Store(IcostState.fromJson(d));
}

Account _hkStock(Store store) {
  final acc = store.addAccount({
    'id': 'hkstock',
    'name': '港股票账户',
    'type': 'invest',
    'currency': 'HKD',
    'balance': 0,
  });
  final maps = stockHoldingMaps(acc);
  maps.add({
    'id': 'h1',
    'code': '00700',
    'name': '腾讯控股',
    'market': 'hk',
    'shares': 100,
    'cost': 300,
    'price': 320,
    'currency': 'HKD',
  });
  return acc;
}

void main() {
  test('港股收盘后生成当日盈亏：金额正确、不改余额、不计收支预算', () {
    final store = _store();
    final acc = _hkStock(store);
    final before = store.accTotalBase(acc);
    final baseLen = store.state.records.length;
    final quotes = {
      'h1': StockQuote(
          price: 320,
          name: '腾讯控股',
          prevClose: 318,
          quoteAt: DateTime(2026, 12, 3, 16, 8)),
    };

    // 收盘前不生成
    expect(
        generateStockDailyPnl(store, acc, quotes,
            at: DateTime(2026, 12, 3, 10)),
        0);

    // 港股 16:00 收盘后生成一笔
    final n = generateStockDailyPnl(store, acc, quotes,
        at: DateTime(2026, 12, 3, 16, 30));
    expect(n, 1);
    final rec = store.state.records.first;
    expect(rec.type, 'income');
    expect(rec.currency, 'HKD');
    expect(rec.amount, closeTo(200, 0.01));
    expect(rec.raw['noBalance'], isTrue);
    expect(rec.excludeFromStats, isTrue);
    expect(rec.excludeFromBudget, isTrue);
    // 账户余额不受盈亏记录影响
    expect(store.accTotalBase(acc), closeTo(before, 0.01));

    // 同一天再次打开不重复生成
    expect(
        generateStockDailyPnl(store, acc, quotes,
            at: DateTime(2026, 12, 3, 20)),
        0);
    expect(store.state.records.length, baseLen + 1);

    // 记录按系统账单展示：名称是盈亏、不可编辑
    final face = recordFace(store, rec);
    expect(face.isSystem, isTrue);
    expect(face.name, contains('股票当日盈亏'));
    expect(store.category(rec.catId)?.id, rec.catId,
        reason: 'catId 必须是真实存在的分类');
  });

  test('亏损按支出记录生成，删除不会改动余额', () {
    final store = _store();
    final acc = _hkStock(store);
    final before = store.accTotalBase(acc);
    final quotes = {
      'h1': StockQuote(
          price: 312,
          name: '腾讯控股',
          prevClose: 318,
          quoteAt: DateTime(2026, 12, 3, 16, 8)),
    };
    expect(
        generateStockDailyPnl(store, acc, quotes,
            at: DateTime(2026, 12, 3, 16, 30)),
        1);
    final rec = store.state.records.first;
    expect(rec.type, 'expense');
    expect(rec.amount, closeTo(600, 0.01));
    expect(store.deleteRecord(rec.id), isFalse, reason: '盈亏记录不允许删除');
    expect(store.accTotalBase(acc), closeTo(before, 0.01));
  });

  test('周末休市不生成盈亏，也不占用当天的去重标记', () {
    final store = _store();
    final acc = _hkStock(store);
    final baseLen = store.state.records.length;
    final quotes = {
      'h1': const StockQuote(price: 320, name: '腾讯控股', prevClose: 318),
    };
    // 2026-12-05 是周六，即便过了 16:00 也不生成
    expect(
        generateStockDailyPnl(store, acc, quotes,
            at: DateTime(2026, 12, 5, 16, 30)),
        0);
    expect(store.state.records.length, baseLen);
    // 周末不能写标记：紧接的周一同一批行情仍要正常生成
    final mondayQuotes = {
      'h1': StockQuote(
          price: 320,
          name: '腾讯控股',
          prevClose: 318,
          quoteAt: DateTime(2026, 12, 7, 16, 8)),
    };
    expect(
        generateStockDailyPnl(store, acc, mondayQuotes,
            at: DateTime(2026, 12, 7, 16, 30)),
        1);
    expect(store.state.records.length, baseLen + 1);
  });

  test('法定节假日休市：行情是上一交易日的不生成，保护上一日记录', () {
    final store = _store();
    final acc = _hkStock(store);
    final quotes = {
      // 行情时间是 12-04（上一交易日），但「今天」是 12-07
      'h1': StockQuote(
          price: 320,
          name: '腾讯控股',
          prevClose: 318,
          quoteAt: DateTime(2026, 12, 4, 16, 8)),
    };
    expect(
        generateStockDailyPnl(store, acc, quotes,
            at: DateTime(2026, 12, 7, 16, 30)),
        0,
        reason: '休市日接口返回旧行情，不能重复记成今日盈亏');
  });
}
