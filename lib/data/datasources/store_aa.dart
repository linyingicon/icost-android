part of 'store.dart';

extension StoreAa on Store {
  /// 所有 AA 账单（存在 state.raw['aaBills']，与 Web 端共用 JSON）
  List<Map<String, dynamic>> get aaBills {
    final raw = state.raw['aaBills'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return [
      for (final e in raw)
        if (e is Map) e.cast<String, dynamic>()
    ];
  }

  Map<String, dynamic>? aaBill(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final b in aaBills) {
      if ('${b['id']}' == id) return b;
    }
    return null;
  }

  Map<String, dynamic>? aaOf(Record? r) =>
      r == null ? null : aaBill('${r.raw['aaId'] ?? ''}');

  /// 待收合计（参与人应摊 − 已收）
  num aaUnpaid(Map bill) {
    final parts = bill['participants'];
    if (parts is! List) return 0;
    num sum = 0;
    for (final p in parts) {
      if (p is! Map) continue;
      final d = (num.tryParse('${p['share'] ?? 0}') ?? 0) -
          (num.tryParse('${p['paid'] ?? 0}') ?? 0);
      if (d > 0) sum += d;
    }
    return round2(sum);
  }

  /// AA 待收账户是否已全部收齐：所有关联 AA 组都已结清且账户无余额。
  /// 用于收款完成后从「应收」列表里结束这条记录。
  bool aaReceivableDone(Account acc) {
    if (acc.type != 'receivable') return false;
    final bills =
        aaBills.where((b) => '${b['receivableAccountId']}' == acc.id).toList();
    if (bills.isEmpty) return false;
    for (final b in bills) {
      if ('${b['status']}' == 'settled') continue;
      if (aaUnpaid(b) > 0.005) return false;
    }
    return accTotalBase(acc).abs() < 0.005;
  }

  /// 设置页预览用：与落账共用同一套分摊算法
  Map<String, dynamic> aaPreview(
          num principal, num fee, num discount, Map cfg) =>
      _aaPlan(principal, fee, discount, cfg);

  /// 计算 AA 分摊：本金按均分 / 自定义份额拆分，手续费和优惠人均分摊到分。
  Map<String, dynamic> _aaPlan(num principal, num fee, num discount, Map cfg) {
    var people = (num.tryParse('${cfg['people'] ?? 2}') ?? 2).toInt();
    if (people < 2) people = 2;
    if (people > 50) people = 50;
    final feePer = round2(fee / people);
    final discountPer = round2(discount / people);
    final total = round2(principal + fee - discount);

    final rawShares = cfg['shares'];
    final shares = <double>[];
    if ('${cfg['mode'] ?? ''}' == 'custom' &&
        rawShares is List &&
        rawShares.length == people) {
      for (final e in rawShares) {
        final v = num.tryParse('$e') ?? 0;
        shares.add(round2(v < 0 ? 0 : v));
      }
      // 自定义份额与本金总额有差额时落到「我」头上
      final sum = shares.fold<double>(0, (a, b) => a + b);
      final diff = round2(principal - sum);
      shares[0] = round2(shares[0] + diff);
      // 「我」不能为负：超出部分从其他人头上按从大到小扣回来，保证合计仍等于本金
      if (shares[0] < 0) {
        var deficit = round2(-shares[0]);
        shares[0] = 0;
        final rest = [for (var i = 1; i < shares.length; i++) i]
          ..sort((a, b) => shares[b].compareTo(shares[a]));
        for (final i in rest) {
          if (deficit <= 0) break;
          final take = round2(math.min(shares[i], deficit));
          if (take <= 0) continue;
          shares[i] = round2(shares[i] - take);
          deficit = round2(deficit - take);
        }
      }
    } else {
      // 均分：按分向下取整，余数补给前几位（我排第一）
      final base = (principal * 100 / people).floorToDouble() / 100;
      for (var i = 0; i < people; i++) {
        shares.add(base);
      }
      var cents = ((principal - base * people) * 100).round();
      for (var i = 0; i < people && cents > 0; i++, cents--) {
        shares[i] = round2(shares[i] + 0.01);
      }
    }

    final names = <String>[];
    final rawNames = cfg['names'];
    for (var i = 0; i < people - 1; i++) {
      final n = (rawNames is List && i < rawNames.length)
          ? '${rawNames[i]}'.trim()
          : '';
      names.add(n.isEmpty ? '好友${i + 1}' : n);
    }

    final owed = <double>[];
    for (var i = 1; i < people; i++) {
      final v = round2(shares[i] + feePer - discountPer);
      owed.add(v < 0 ? 0 : v);
    }

    return {
      'people': people,
      'principal': round2(principal),
      'fee': round2(fee),
      'discount': round2(discount),
      'total': total,
      'shares': shares,
      'names': names,
      'owed': owed,
      'feePer': feePer,
      'discountPer': discountPer,
      'myPrincipal': shares[0],
      'myTotal': round2(shares[0] + feePer - discountPer),
      'othersOwed': round2(owed.fold<double>(0, (a, b) => a + b)),
      'receivableAccountId': '${cfg['receivableAccountId'] ?? ''}',
    };
  }

  /// 落账：主账单（已换成我的份额）+ 代付转账 + aaBills 元数据。
  void _createAaGroup(Map<String, dynamic> main, Map<String, dynamic> plan) {
    markRecordsChanged();
    final aaId = 'aa${_uid()}';
    main['aaId'] = aaId;
    main['aaTotal'] = plan['total'];
    main['aaShare'] = plan['myTotal'];
    main['aaPeople'] = plan['people'];
    main['aaReceivableId'] = plan['receivableAccountId'];

    final recAccId = '${plan['receivableAccountId'] ?? ''}';
    final recAcc = account(recAccId);
    final owed = (plan['othersOwed'] as num).toDouble();
    var transferId = '';
    if (owed > 0 && recAcc != null) {
      final currency = '${main['currency']}';
      final recCur = accMain(recAcc);
      final toAmount =
          currency == recCur ? owed : round2(convert(owed, currency, recCur));
      final t = addRecord({
        'type': 'transfer',
        'amount': owed,
        'currency': currency,
        'accountId': main['accountId'],
        'toAccountId': recAccId,
        'toCurrency': recCur,
        'toAmount': toAmount,
        'note': 'AA 代付',
        'date': main['date'],
        'ledger': main['ledger'],
        'excludeFromStats': true,
        'excludeFromBudget': true,
        'extra': {'aaId': aaId, 'aaTransfer': true},
      });
      transferId = t.id;
    }

    final names = plan['names'] as List<String>;
    final shares = plan['shares'] as List<double>;
    final owedList = plan['owed'] as List<double>;
    final participants = <Map<String, dynamic>>[];
    for (var i = 0; i < names.length; i++) {
      participants.add({
        'name': names[i],
        'principal': shares[i + 1],
        'share': owedList[i],
        'paid': 0.0,
      });
    }

    final groups =
        state.raw['aaBills'] as List? ?? (state.raw['aaBills'] = <dynamic>[]);
    groups.add(<String, dynamic>{
      'id': aaId,
      'ownerRecordId': main['id'],
      'transferRecordId': transferId,
      'currency': main['currency'],
      'principal': plan['principal'],
      'fee': plan['fee'],
      'discount': plan['discount'],
      'total': plan['total'],
      'people': plan['people'],
      'myPrincipal': plan['myPrincipal'],
      'myShare': plan['myTotal'],
      'feePer': plan['feePer'],
      'discountPer': plan['discountPer'],
      'participants': participants,
      'receivableAccountId': recAccId,
      'status': 'open',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// 记录一笔 AA 回款：应收账户 → 收款账户转账（不计收支），并累计已收。
  Record? payAa(String aaId, int index, num amount, String toAccountId) {
    markRecordsChanged();
    final bill = aaBill(aaId);
    if (bill == null) return null;
    final parts = bill['participants'];
    if (parts is! List || index < 0 || index >= parts.length) return null;
    final p = parts[index];
    if (p is! Map) return null;
    final share = num.tryParse('${p['share'] ?? 0}') ?? 0;
    final paid = num.tryParse('${p['paid'] ?? 0}') ?? 0;
    final remain = round2(share - paid);
    if (remain <= 0) return null;
    var amt = round2(amount);
    if (amt <= 0 || amt > remain) amt = remain;

    final recAccId = '${bill['receivableAccountId'] ?? ''}';
    final recAcc = account(recAccId);
    final toAcc = account(toAccountId);
    if (recAcc == null || toAcc == null) return null;
    final fromCur = accMain(recAcc);
    final toCur = accMain(toAcc);
    final payCur = '${bill['currency'] ?? baseCurrency()}';
    final fromAmount =
        fromCur == payCur ? amt : round2(convert(amt, payCur, fromCur));
    final toAmount = toCur == fromCur
        ? fromAmount
        : round2(convert(fromAmount, fromCur, toCur));

    final t = addRecord({
      'type': 'transfer',
      'amount': fromAmount,
      'currency': fromCur,
      'accountId': recAccId,
      'toAccountId': toAccountId,
      'toCurrency': toCur,
      'toAmount': toAmount,
      'note': 'AA 收款 · ${p['name']}',
      'date': isoNow(),
      'ledger': state.ledger,
      'excludeFromStats': true,
      'excludeFromBudget': true,
      'extra': {
        'aaId': aaId,
        'aaPay': true,
        'aaParticipant': index,
        // 按账单币种留痕本次已收金额：删除收款时用它回退参与人已收，
        // 不能用转账记录里的账户币种金额（跨币种会退错数）。
        'aaPaidAmount': amt,
      },
    });

    p['paid'] = round2(paid + amt);
    var settled = true;
    for (final x in parts) {
      if (x is! Map) continue;
      final d = (num.tryParse('${x['share'] ?? 0}') ?? 0) -
          (num.tryParse('${x['paid'] ?? 0}') ?? 0);
      if (round2(d) > 0) settled = false;
    }
    bill['status'] = settled ? 'settled' : 'open';
    markRecordsChanged();
    return t;
  }

  /// 回退并移除一整组 AA 账单（主账单 / 从属账单 / 代付 / 收款）。
  void _purgeRecordGroup(String id) {
    markRecordsChanged();
    final list = state.raw['records'] as List? ?? const [];
    String? aaId;
    for (final e in list) {
      if (e is Map && '${e['id']}' == id) {
        if (e['aaId'] != null) aaId = '${e['aaId']}';
        break;
      }
    }
    final targets = <Map>[];
    for (final e in list) {
      if (e is! Map) continue;
      if ('${e['id']}' == id ||
          '${e['companionOf'] ?? ''}' == id ||
          (aaId != null && '${e['aaId'] ?? ''}' == aaId)) {
        targets.add(e);
      }
    }
    for (final e in targets) {
      final rm = e.cast<String, dynamic>();
      _apply(rm, -1);
      if ('${rm['rcStatus'] ?? ''}' == 'posted') {
        final pts = rcPostablePoints(rm);
        final arrived = num.tryParse('${rm['rcArrivedPoints'] ?? 0}') ?? 0;
        _addRcBalance('${rm['rcAccountId'] ?? ''}',
            -(arrived > 0 ? arrived : pts), '${rm['rcSubCurrency'] ?? 'HKD'}');
      }
    }
    list.removeWhere((e) => targets.contains(e));
    if (aaId != null) {
      final groups = state.raw['aaBills'];
      if (groups is List) {
        groups.removeWhere((g) => g is Map && '${g['id']}' == aaId);
      }
    }
  }

  /// 删除 AA 组（含从属账单 / 代付 / 收款）。
  /// 找不到 aaId（例如普通账单）时返回 false，交回原有删除流程。
  bool _deleteAaGroupIfAny(String id, Map<String, dynamic> map) {
    String? aaId = map['aaId'] == null ? null : '${map['aaId']}';
    if (aaId == null && map['companionOf'] != null) {
      final parentId = '${map['companionOf']}';
      for (final r in records) {
        if (r.id == parentId) {
          if (r.raw['aaId'] != null) aaId = '${r.raw['aaId']}';
          break;
        }
      }
    }
    if (aaId == null) return false;
    final bill = aaBill(aaId);
    final ownerId = '${bill?['ownerRecordId'] ?? id}';
    final list = state.raw['records'] as List? ?? const [];
    final group = <Map>[];
    for (final e in list) {
      if (e is! Map) continue;
      if ('${e['aaId'] ?? ''}' == aaId ||
          '${e['companionOf'] ?? ''}' == ownerId) {
        group.add(e);
      }
    }
    if (group.isEmpty) return false;

    final touched = <String>{};
    for (final e in group) {
      final rm = e.cast<String, dynamic>();
      touched.add('${rm['accountId'] ?? ''}');
      touched.add('${rm['toAccountId'] ?? ''}');
      _apply(rm, -1);
      if ('${rm['rcStatus'] ?? ''}' == 'posted') {
        final pts = rcPostablePoints(rm);
        final arrived = num.tryParse('${rm['rcArrivedPoints'] ?? 0}') ?? 0;
        _addRcBalance('${rm['rcAccountId'] ?? ''}',
            -(arrived > 0 ? arrived : pts), '${rm['rcSubCurrency'] ?? 'HKD'}');
      }
    }
    final live = state.raw['records'] as List;
    live.removeWhere((e) => group.contains(e));

    final groups = state.raw['aaBills'];
    if (groups is List) {
      groups.removeWhere((g) => g is Map && '${g['id']}' == aaId);
    }
    _zeroBalanceWhenNoRecords(touched);
    return true;
  }

  /// 部分字段编辑 AA 主账单时，让代付转账跟随账户 / 日期 / 账本。
  void _syncAaTransfer(Map<String, dynamic> next) {
    markRecordsChanged();
    final aaId = next['aaId'];
    if (aaId == null) return;
    final list = state.raw['records'] as List? ?? const [];
    for (final e in list) {
      if (e is! Map) continue;
      if ('${e['aaId'] ?? ''}' != '$aaId' || e['aaTransfer'] != true) continue;
      final t = e.cast<String, dynamic>();
      final newAcc = '${next['accountId'] ?? ''}';
      final accChanged = newAcc != '${t['accountId'] ?? ''}';
      if (accChanged) _apply(t, -1);
      t['accountId'] = newAcc;
      t['date'] = next['date'];
      t['ledger'] = next['ledger'];
      if (accChanged) _apply(t, 1);
      break;
    }
  }

  /// 删除收款转账后回退对应参与人的已收金额。
  void _undoAaPayment(Map<String, dynamic> map) {
    final aaId = map['aaId'];
    if (aaId == null) return;
    final bill = aaBill('$aaId');
    if (bill == null) return;
    final parts = bill['participants'];
    if (parts is! List) return;
    final idx = (num.tryParse('${map['aaParticipant'] ?? -1}') ?? -1).toInt();
    if (idx < 0 || idx >= parts.length) return;
    final p = parts[idx];
    if (p is! Map) return;
    final paid = num.tryParse('${p['paid'] ?? 0}') ?? 0;
    // 优先用账单币种的留痕金额；老数据没有该字段时把转账金额换算回账单币种。
    final payCur = '${bill['currency'] ?? baseCurrency()}';
    final fromCur = '${map['currency'] ?? payCur}';
    final legAmount = num.tryParse('${map['amount'] ?? 0}') ?? 0;
    final rawPaid = num.tryParse('${map['aaPaidAmount'] ?? ''}');
    final amount = rawPaid ??
        (fromCur == payCur ? legAmount : convert(legAmount, fromCur, payCur));
    final left = round2(paid - amount);
    p['paid'] = left < 0 ? 0.0 : left;
    var settled = true;
    for (final x in parts) {
      if (x is! Map) continue;
      final d = (num.tryParse('${x['share'] ?? 0}') ?? 0) -
          (num.tryParse('${x['paid'] ?? 0}') ?? 0);
      if (round2(d) > 0) settled = false;
    }
    bill['status'] = settled ? 'settled' : 'open';
  }
}
