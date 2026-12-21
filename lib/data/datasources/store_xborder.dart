part of 'store.dart';

extension StoreXborder on Store {
  /// 后台按账户/银行名称判断发卡地区：命中返回 'hk'/'cn'，否则 null。
  /// 表单不再让用户手选地区，保存时用它做最终判定。
  String? regionByName(String name) {
    // 双区银行的内地实体必须先于香港关键词判定：汇丰银行(中国)、渣打银行(中国)
    // 等名称含「汇丰/渣打/东亚银行…」香港关键词，不先排除会被误判为香港卡。
    if (RegExp(_cnSubsidiaryPattern, caseSensitive: false).hasMatch(name))
      return 'cn';
    if (RegExp(_hkNamePattern, caseSensitive: false).hasMatch(name))
      return 'hk';
    if (RegExp(_cnNamePattern).hasMatch(name)) return 'cn';
    return null;
  }

  String regionOf(Account? a) {
    if (a == null) return 'cn';
    if (a.type == 'rc') return 'hk';
    final byName = regionByName(a.name);
    if (byName != null) return byName;
    final r = a.raw['region'] == null ? '' : '${a.raw['region']}'.trim();
    if (r == 'hk' || r == 'cn') return r;
    return accMain(a) == 'HKD' ? 'hk' : 'cn';
  }

  /// 内地储蓄卡 → 香港储蓄卡
  bool isCrossBorderTransfer(Account? from, Account? to) {
    if (from == null || to == null || from.id == to.id) return false;
    if (!(from.type == 'fund' || from.type == 'recharge')) return false;
    if (!(to.type == 'fund' || to.type == 'recharge')) return false;
    return regionOf(from) == 'cn' && regionOf(to) == 'hk';
  }

  /// 跨境转账实际汇率：1 单位转出币种能换多少到账币种。
  /// 以记录里保存的到账金额为准；手续费 / 优惠记在转入卡时先并入换算基数。
  /// 老记录没有落 xborderRate 时也能实时算出，不依赖迁移。
  double crossBorderRateOf(Record? r) {
    if (r == null || r.type != 'transfer') return 0;
    final saved = r.raw['xborderRate'];
    if (saved is num && saved > 0) return saved.toDouble();
    return _crossBorderRateFromRaw(r.raw, this);
  }

  double _crossBorderRateFromRaw(Map<String, dynamic> rec, Store s) {
    final amount = (num.tryParse('${rec['amount'] ?? 0}') ?? 0).toDouble();
    final fee = (num.tryParse('${rec['fee'] ?? 0}') ?? 0).toDouble();
    final discount = (num.tryParse('${rec['discount'] ?? 0}') ?? 0).toDouble();
    final feeSide = '${rec['feeSide'] ?? 'to'}' == 'from' ? 'from' : 'to';
    final rawDiscountSide = '${rec['discountSide'] ?? ''}';
    final discountSide = rawDiscountSide == 'from' || rawDiscountSide == 'to'
        ? rawDiscountSide
        : feeSide;
    final net = amount -
        (feeSide == 'to' ? fee : 0) +
        (discountSide == 'to' ? discount : 0);
    if (net <= 0) return 0;
    final toCur = '${rec['toCurrency'] ?? ''}';
    final fromCur = '${rec['currency'] ?? ''}';
    final received = rec['toAmount'] == null
        ? s.convert(net, fromCur, toCur)
        : (num.tryParse('${rec['toAmount']}') ?? 0).toDouble();
    return received / net;
  }

  /// 香港 → 内地（回程）跨境转账
  bool isReverseCrossBorderTransfer(Account? from, Account? to) {
    if (from == null || to == null || from.id == to.id) return false;
    if (!(from.type == 'fund' || from.type == 'recharge')) return false;
    if (!(to.type == 'fund' || to.type == 'recharge')) return false;
    return regionOf(from) == 'hk' && regionOf(to) == 'cn';
  }

  /// 为香港→内地回程匹配对应去程，算人民币往返损益。
  /// 支持多笔不同汇率的去程、一次转回：按日期升序累计凑够回程用掉的港币，
  /// 各笔按各自汇率折算人民币投入后整体加权，得出总成本。
  /// 回程港币少于去程合计时按港币占比折算，最后一笔按比例部分计入。
  CrossBorderRoundTrip? crossBorderRoundTrip(Record back,
      {bool persist = true}) {
    if (back.type != 'transfer') return null;
    final from = account(back.accountId);
    final to = account(back.toAccountId);
    if (!isReverseCrossBorderTransfer(from, to)) return null;
    if (back.currency != 'HKD' || back.toCurrency != 'CNY') return null;
    final usedHkd = back.amount.toDouble();
    if (usedHkd <= 0) return null;
    final receivedCny =
        (back.toAmount ?? convert(usedHkd, 'HKD', 'CNY')).toDouble();

    final candidates = records.where((r) {
      if (r.type != 'transfer' || r.id == back.id) return false;
      if (r.currency != 'CNY' || r.toCurrency != 'HKD') return false;
      if (r.date.compareTo(back.date) > 0) return false;
      return isCrossBorderTransfer(
          account(r.accountId), account(r.toAccountId));
    }).toList();
    // 没有可匹配的去程（如去程记录已删、或补记的回程）：优先复用已保存的整体汇率
    if (candidates.isEmpty) return _tripFromSavedRate(back);
    // 先按日期升序（先换的先用），同日再按港币金额大的优先，保证累计稳定
    candidates.sort((a, b) {
      final d = a.date.compareTo(b.date);
      if (d != 0) return d;
      final ha = (a.toAmount ?? convert(a.amount, 'CNY', 'HKD')).toDouble();
      final hb = (b.toAmount ?? convert(b.amount, 'CNY', 'HKD')).toDouble();
      return hb.compareTo(ha);
    });

    // 累计各去程的港币，凑够本次回程用到的港币；按占比折算每笔投入人民币
    final picked = <Record>[];
    var outHkd = 0.0; // 参与去程的港币总额
    var pickedHkd = 0.0; // 实际取用的港币（凑够回程用量）
    var spentCny = 0.0;
    var remainHkd = usedHkd;
    for (final r in candidates) {
      final hkd = (r.toAmount ?? convert(r.amount, 'CNY', 'HKD')).toDouble();
      if (hkd <= 0) continue;
      final cny = r.amount.toDouble();
      final take = remainHkd >= hkd ? hkd : remainHkd;
      // 该笔按 (取用港币 / 该笔港币) 占比折算投入的人民币
      spentCny += cny * (take / hkd);
      outHkd += hkd;
      pickedHkd += take;
      picked.add(r);
      remainHkd -= take;
      if (remainHkd <= 0.005) break;
    }
    if (picked.isEmpty || pickedHkd <= 0) return _tripFromSavedRate(back);

    // outHkd 为参与去程的总额，partial 据此提示「只转回部分」；
    // 回程港币多于所有去程合计时 outHkd < usedHkd，差额视为无对应去程的成本。
    final trip = CrossBorderRoundTrip(
      outbound: picked.first,
      outbounds: List.unmodifiable(picked),
      inbound: back,
      spentCny: round2(spentCny),
      receivedCny: round2(receivedCny),
      outHkd: round2(outHkd),
      usedHkd: round2(usedHkd),
      pickedHkd: round2(pickedHkd),
    );
    // 只要算出整体汇率就自动落库（回程记录 + 全局最近汇率），
    // 供以后去程记录变化或没有去程时继续复用。预览用的临时记录不落库。
    if (persist &&
        back.id != '__preview__' &&
        records.any((r) => r.id == back.id)) {
      _persistTripRate(back, trip);
    }
    return trip;
  }

  /// 换汇盈亏总账：汇总所有香港→内地回程的人民币投入、到账与盈亏。
  /// 返回按回程日期倒序排列的每一笔往返，以及合计投入 / 到账 / 差额。
  /// 汇总遍历不写库，避免打开总账页时反复改写已保存汇率。
  CrossBorderPnlLedger crossBorderPnlLedger() {
    final trips = <CrossBorderRoundTrip>[];
    for (final r in records) {
      final trip = crossBorderRoundTrip(r, persist: false);
      if (trip != null) trips.add(trip);
    }
    trips.sort((a, b) => b.inbound.date.compareTo(a.inbound.date));
    var spent = 0.0;
    var received = 0.0;
    var hkd = 0.0;
    for (final t in trips) {
      spent += t.spentCny;
      received += t.receivedCny;
      hkd += t.usedHkd;
    }
    return CrossBorderPnlLedger(
      trips: List.unmodifiable(trips),
      spentCny: round2(spent),
      receivedCny: round2(received),
      usedHkd: round2(hkd),
    );
  }

  /// 读取已保存的港币往返整体汇率（全局最近一次），供无去程可匹配时复用。
  Map<String, dynamic>? savedTripRate() {
    final v = state.raw['xborderTripRate'];
    if (v is! Map) return null;
    final m = Map<String, dynamic>.from(v);
    final outRate = (num.tryParse('${m['outRate'] ?? 0}') ?? 0).toDouble();
    if (outRate <= 0) return null;
    m['outRate'] = outRate;
    m['backRate'] = (num.tryParse('${m['backRate'] ?? 0}') ?? 0).toDouble();
    return m;
  }

  /// 对外暴露已保存的整体去程汇率（1 人民币换多少港币），无则 0。
  double savedCrossBorderTripRate() {
    final s = savedTripRate();
    return s == null ? 0 : (s['outRate'] as num).toDouble();
  }

  /// 把一次算出的多笔去程整体汇率落库：写回该回程记录并更新全局最近汇率。
  /// 以后即使去程记录被删除，也能用已保存的整体汇率继续计算往返损益。
  void _persistTripRate(Record back, CrossBorderRoundTrip trip) {
    final savedAt = isoNow();
    final outRate = _roundRate(trip.outRate);
    final backRate = _roundRate(trip.backRate);
    final raw = back.raw;
    raw['xborderTripOutRate'] = outRate;
    raw['xborderTripBackRate'] = backRate;
    raw['xborderTripSpentCny'] = trip.spentCny;
    raw['xborderTripUsedHkd'] = trip.usedHkd;
    raw['xborderTripRecvCny'] = trip.receivedCny;
    raw['xborderTripOutIds'] = trip.outbounds.map((r) => r.id).toList();
    raw['xborderTripSavedAt'] = savedAt;
    state.raw['xborderTripRate'] = <String, dynamic>{
      'outRate': outRate,
      'backRate': backRate,
      'spentCny': trip.spentCny,
      'usedHkd': trip.usedHkd,
      'savedAt': savedAt,
      'backId': back.id,
    };
  }

  /// 无去程可匹配时，用已保存的整体汇率继续计算本次回程的往返损益。
  /// 优先读该回程自身保存的快照，否则读全局最近一次汇率。
  CrossBorderRoundTrip? _tripFromSavedRate(Record back) {
    Map<String, dynamic>? saved;
    final ownRate =
        (num.tryParse('${back.raw['xborderTripOutRate'] ?? 0}') ?? 0)
            .toDouble();
    if (ownRate > 0) {
      saved = <String, dynamic>{
        'outRate': ownRate,
        'backRate':
            (num.tryParse('${back.raw['xborderTripBackRate'] ?? 0}') ?? 0)
                .toDouble(),
        'savedAt': '${back.raw['xborderTripSavedAt'] ?? ''}',
      };
    } else {
      saved = savedTripRate();
    }
    if (saved == null) return null;
    final outRate = (saved['outRate'] as num).toDouble();
    if (outRate <= 0) return null;
    final usedHkd = back.amount.toDouble();
    if (usedHkd <= 0) return null;
    final receivedCny =
        (back.toAmount ?? convert(usedHkd, 'HKD', 'CNY')).toDouble();
    // 用保存的整体去程汇率反推本次港币对应的人民币投入成本：
    // outRate = 港币 / 人民币，所以 投入人民币 = 港币 / outRate。
    final spentCny = usedHkd / outRate;
    return CrossBorderRoundTrip(
      outbound: back, // 去程已不存在，用回程自身占位（详情页点击不会跳到错误记录）
      outbounds: const [],
      inbound: back,
      spentCny: round2(spentCny),
      receivedCny: round2(receivedCny),
      outHkd: round2(usedHkd),
      usedHkd: round2(usedHkd),
      pickedHkd: round2(usedHkd),
      fromSaved: true,
      savedAt: '${saved['savedAt'] ?? ''}',
    );
  }

  /// 汇率保留 6 位，避免浮点尾差污染展示与备份。
  double _roundRate(double v) => (v * 1e6).round() / 1e6;

  /// 跨境转账保存汇率字段：实际汇率 + 当时的内置参考汇率。
  void _writeCrossBorderRate(Map<String, dynamic> rec,
      {required double net, required String fromCur, required String toCur}) {
    if (net <= 0) return;
    final toAmount = num.tryParse('${rec['toAmount'] ?? 0}') ?? 0;
    rec['xborderRate'] = _roundRate(toAmount / net);
    rec['xborderRefRate'] = _roundRate(convert(1, fromCur, toCur));
  }
}
