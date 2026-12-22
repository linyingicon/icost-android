import 'dart:math' as math;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// P6：把 Web 版 data.js 里"记账工具"一族能力搬到 Flutter。
/// 全部以 Map 为事实来源，字段与 Web 完全同名，保证导出 / 同步 / 回迁零丢失。
///
/// 覆盖：报销 / 退款追踪、分期还款计划与到期自动落账、固定周期账单、
///       存钱计划与自动存入、账单搜索。
extension StoreAutomation on Store {
  // ---------- 日期工具（对齐 Web 的 dayKey / iso / ym） ----------
  String dayKey(DateTime d) => dateKey(d);
  String isoAt(DateTime d) => '${dateKey(d)}T${pad2(d.hour)}:${pad2(d.minute)}';
  String ymOf(DateTime d) => monthKeyOf(d);

  DateTime _startDateOf(Map<String, dynamic> p) {
    final s = '${p['startDate'] ?? ''}';
    final parts = s.split('-');
    if (parts.length == 3) {
      final y = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      final d = int.tryParse(parts[2]);
      if (y != null &&
          m != null &&
          d != null &&
          m >= 1 &&
          m <= 12 &&
          d >= 1 &&
          d <= 31) {
        return DateTime(y, m, d);
      }
    }
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  int _numOf(dynamic v) {
    final n = _numV(v);
    return n.isNaN || n.isInfinite ? 0 : n.toInt();
  }

  num _numV(dynamic v) {
    final n = v is num ? v : (num.tryParse('$v') ?? 0);
    return (n.isNaN || n.isInfinite) ? 0 : n;
  }

  // ---------- 报销 / 退款追踪 ----------

  /// 待追踪的支出（退款待到账 + 报销待到账），按预计日期排序
  List<Record> pendingTrackings() {
    final list = currentLedgerRecords().where((r) =>
        r.type == 'expense' &&
        (r.raw['refundStatus'] == 'pending' ||
            r.raw['claimStatus'] == 'pending'));
    return list.toList()
      ..sort((a, b) {
        final ka =
            '${a.raw['refundStatus'] == 'pending' ? (a.raw['refundExpectedAt'] ?? a.date) : (a.raw['claimExpectedAt'] ?? a.date)}';
        final kb =
            '${b.raw['refundStatus'] == 'pending' ? (b.raw['refundExpectedAt'] ?? b.date) : (b.raw['claimExpectedAt'] ?? b.date)}';
        return ka.compareTo(kb);
      });
  }

  /// 在途转账：已从转出账户扣款，尚未计入转入账户
  List<Record> pendingTransfers() {
    final list = currentLedgerRecords()
        .where((r) => r.type == 'transfer' && r.raw['pendingTransfer'] == true);
    return list.toList()
      ..sort((a, b) {
        final ka = a.transferExpectedAt.isEmpty ? a.date : a.transferExpectedAt;
        final kb = b.transferExpectedAt.isEmpty ? b.date : b.transferExpectedAt;
        return ka.compareTo(kb);
      });
  }

  /// 收支延迟到账：记账时未动账户余额，待到账登记后才扣/加
  List<Record> pendingSettlements() {
    final list = currentLedgerRecords().where((r) =>
        (r.type == 'expense' || r.type == 'income') &&
        r.raw['pendingSettlement'] == true);
    return list.toList()
      ..sort((a, b) {
        final ka =
            a.settlementExpectedAt.isEmpty ? a.date : a.settlementExpectedAt;
        final kb =
            b.settlementExpectedAt.isEmpty ? b.date : b.settlementExpectedAt;
        return ka.compareTo(kb);
      });
  }

  /// 启动时 / 回到前台 / 前台定时调用：把所有已到期的延迟到账记录
  /// （转账 / 收支 / 退款 / 报销）按原金额自动入账，无需手动登记。
  /// 返回本次自动入账的笔数。
  ///
  /// 只要设置了预计到账日期，到期即自动入账；autoArrive 仅为兼容旧数据的
  /// 历史字段，不再作为门槛。RC 积分一律手动点到账，不在此列。
  int runAutoArrivals({DateTime? at}) {
    final now = at ?? DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    bool due(String expected) =>
        expected.length >= 10 &&
        expected.substring(0, 10).compareTo(today) <= 0;

    // 先收集待处理 id：到账会往 records 追加新记录，避免遍历中改集合
    final dueItems = <({String id, String kind})>[];
    for (final r in records) {
      final raw = r.raw;
      // 封账账本只读：不到账、不入账，也不生成关联收入
      final recLedger = r.raw['ledger'] == null || '${r.raw['ledger']}'.isEmpty
          ? state.ledger
          : '${r.raw['ledger']}';
      if (ledgerIsClosed(recLedger)) continue;
      if (r.type == 'transfer' && raw['pendingTransfer'] == true) {
        if (due('${raw['transferExpectedAt'] ?? ''}')) {
          dueItems.add((id: r.id, kind: 'transfer'));
        }
        continue;
      }
      if ((r.type == 'expense' || r.type == 'income') &&
          raw['pendingSettlement'] == true) {
        if (due('${raw['settlementExpectedAt'] ?? ''}')) {
          dueItems.add((id: r.id, kind: 'settlement'));
        }
        continue;
      }
      if (r.type != 'expense') continue;
      if (raw['refundStatus'] == 'pending') {
        if (due('${raw['refundExpectedAt'] ?? ''}')) {
          dueItems.add((id: r.id, kind: 'refund'));
        }
      } else if (raw['claimStatus'] == 'pending') {
        if (due('${raw['claimExpectedAt'] ?? ''}')) {
          dueItems.add((id: r.id, kind: 'claim'));
        }
      }
    }

    var done = 0;
    for (final item in dueItems) {
      final ok = switch (item.kind) {
        'transfer' => confirmTransferArrival(item.id),
        'settlement' => confirmSettlementArrival(item.id),
        'refund' => settleRefund(item.id) != null,
        'claim' => settleClaim(item.id),
        _ => false,
      };
      if (!ok) continue;
      // 入账成功后清掉历史自动标记：四种到账完成都会清各自 pending 状态，
      // 这里再清一次 autoArrive，避免旧数据残留误导（同名一次性字段）。
      for (final r in records) {
        if (r.id == item.id) {
          r.raw.remove('autoArrive');
          break;
        }
      }
      done++;
    }
    return done;
  }

  /// 待到账的 Pulse / Reward+ 积分（一律手动点到账，不设自动到账日）
  List<Record> pendingRcPoints() {
    final list = currentLedgerRecords().where((r) {
      if (r.raw['rcStatus'] != 'pending') return false;
      // 建账户初始积分 / 手动录入的积分默认已入账，不进待到账列表。
      if (isManualRcPoints(r.raw)) return false;
      // 只列出真正还有剩余未入账的记录：全部到账（剩余 0）的不再显示。
      // 口径与账户页「预计到账」格子及明细逐条一致（rcPostPoints − 已到账）。
      final arrived = num.tryParse('${r.raw['rcArrivedPoints'] ?? 0}') ?? 0;
      return (r.rcPostPoints - arrived) > 0;
    });
    return list.toList()..sort((a, b) => a.date.compareTo(b.date));
  }

  /// 已到账历史：曾经走过延迟到账、如今已全部完成的记录。
  /// kind：refund / claim / transfer / settlement / rc。
  /// 判定依据是「到账完成」后仍保留的留痕字段，未走过的普通记录不会出现在这里。
  List<Record> completedArrivals() {
    final list = currentLedgerRecords().where((r) {
      final raw = r.raw;
      // 退款：已标记已退款且有过到账额
      if (r.type == 'expense' && raw['refunded'] == true) return true;
      // 报销：已完成
      if (raw['claimStatus'] == 'done') return true;
      // 转账在途：已完成（pendingTransfer 已清）且曾是待到账转账
      if (r.type == 'transfer' &&
          raw['pendingTransfer'] != true &&
          (raw['transferArrivedAmount'] != null ||
              '${raw['transferExpectedAt'] ?? ''}'.isNotEmpty)) {
        return true;
      }
      // 收支待入账：已完成且曾有到账额留痕
      if ((r.type == 'expense' || r.type == 'income') &&
          raw['pendingSettlement'] != true &&
          '${raw['settlementArrivedAt'] ?? ''}'.isNotEmpty) {
        return true;
      }
      // RC 积分：已入账且产生过明细
      if ('${raw['rcStatus'] ?? ''}' == 'posted' &&
          (raw['rcPostLogs'] as List? ?? const []).isNotEmpty) {
        return true;
      }
      return false;
    }).toList();
    list.sort((a, b) {
      final ka = _completedAt(a);
      final kb = _completedAt(b);
      return kb.compareTo(ka); // 最近完成排前面
    });
    return list;
  }

  /// 已到账记录的完成时间（用于排序与展示）
  String _completedAt(Record r) {
    final raw = r.raw;
    for (final k in [
      'settlementArrivedAt',
      'transferArrivedAt',
      'rcPostedAt',
      'refundedAt',
      'claimArrivedAt'
    ]) {
      final v = '${raw[k] ?? ''}';
      if (v.isNotEmpty) return v;
    }
    final logs = raw['rcPostLogs'];
    if (logs is List && logs.isNotEmpty) {
      return '${(logs.last as Map)['at'] ?? ''}';
    }
    return r.date;
  }

  /// 标记「退款待到账」，pending 不影响账目
  bool setRefundTracking(String id,
      {String expectedAt = '', String target = '', bool autoArrive = false}) {
    final rec = _rawRecord(id);
    if (rec == null || rec['type'] != 'expense') return false;
    rec['refundStatus'] = 'pending';
    rec['claimStatus'] = '';
    rec['claimExpectedAt'] = '';
    rec['claimTarget'] = '';
    rec['claimAccountId'] = '';
    rec['refundExpectedAt'] =
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expectedAt) ? expectedAt : '';
    rec['refundTarget'] = target.trim();
    if (rec['refundArrivedAmount'] == null) rec['refundArrivedAmount'] = 0;
    if (autoArrive) {
      rec['autoArrive'] = true;
    } else {
      rec.remove('autoArrive');
    }
    return true;
  }

  /// 标记「报销待到账」；accountId 为报销款实际到账的卡片
  bool setClaimTracking(String id,
      {String expectedAt = '',
      String target = '',
      String accountId = '',
      String currency = '',
      bool autoArrive = false}) {
    final rec = _rawRecord(id);
    if (rec == null || rec['type'] != 'expense') return false;
    rec['claimStatus'] = 'pending';
    rec['refundStatus'] = '';
    rec['refundExpectedAt'] = '';
    rec['refundTarget'] = '';
    rec['claimExpectedAt'] =
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expectedAt) ? expectedAt : '';
    rec['claimTarget'] = target.trim();
    rec['claimAccountId'] = account(accountId) == null ? '' : accountId;
    if (currency.isNotEmpty) rec['claimCurrency'] = currency;
    if (rec['claimArrivedAmount'] == null) rec['claimArrivedAmount'] = 0;
    if (autoArrive) {
      rec['autoArrive'] = true;
    } else {
      rec.remove('autoArrive');
    }
    return true;
  }

  /// 追踪项到账：refund 走退款收入，claim 走报销收入
  bool completeTracking(String id, String kind) {
    final rec = _rawRecord(id);
    if (rec == null) return false;
    if (kind == 'refund') {
      if (refundRecord(id) == null) return false;
      rec['refundStatus'] = '';
      rec['refundExpectedAt'] = '';
      rec['refundTarget'] = '';
      return true;
    }
    if (kind == 'claim') {
      if (!setClaim(id, 'done')) return false;
      rec['claimExpectedAt'] = '';
      rec['claimTarget'] = '';
      return true;
    }
    return false;
  }

  bool cancelTracking(String id, String kind) {
    final rec = _rawRecord(id);
    if (rec == null) return false;
    if (kind == 'refund') {
      rec['refundStatus'] = '';
      rec['refundExpectedAt'] = '';
      rec['refundTarget'] = '';
    } else if (kind == 'claim') {
      rec['claimStatus'] = '';
      rec['claimExpectedAt'] = '';
      rec['claimTarget'] = '';
      rec['claimAccountId'] = '';
    } else {
      return false;
    }
    return true;
  }

  /// 报销到账：可只登记部分金额，全部到账后标记已完成。
  /// [accountId] 可指定本次到账账户：一笔报销可能分批到不同账户。
  /// [currency] / [amount] 为到账币种与该币种实际到账金额（允许与支出币种不同，
  /// 例如港币支出、人民币到账）；跨币种差额自动记一笔只计损益、不动余额的
  /// 「汇兑损益」从属账单。
  /// [full] 表示本次为全额结清：跨币种时即使实际到账按汇率折回原币少于
  /// 剩余应收（银行点差 / 汇率损失），也按结清处理，差额计入汇兑损益，
  /// 不再留下剩余应收；[full] 为 false 时按部分到账比例累计。
  bool settleClaim(String id,
      {num? amount, String? accountId, String? currency, bool full = false}) {
    final rec = _rawRecord(id);
    if (rec == null || rec['type'] != 'expense' || rec['refunded'] == true) {
      return false;
    }
    final total = round2(num.tryParse('${rec['amount'] ?? 0}') ?? 0);
    final arrived =
        round2(num.tryParse('${rec['claimArrivedAmount'] ?? 0}') ?? 0);
    final remain = round2(total - arrived);
    if (remain <= 0) return false;
    final srcCur = '${rec['currency'] ?? baseCurrency()}';
    final arriveCur = (currency != null && currency.isNotEmpty)
        ? currency
        : '${rec['claimCurrency'] ?? srcCur}';
    final inputArrival = amount == null ? null : round2(amount);
    final cross = arriveCur != srcCur;
    final expectedArrival =
        cross ? round2(convert(remain, srcCur, arriveCur)) : remain;
    var take = remain;
    var arrivalAmount = expectedArrival;
    if (full) {
      // 全额结清：原币剩余全部核销，实际到账以用户填写金额为准（汇率损失走损益）
      take = remain;
      arrivalAmount = inputArrival ?? expectedArrival;
    } else if (inputArrival != null) {
      take = cross
          ? round2(convert(inputArrival, arriveCur, srcCur))
          : inputArrival;
      if (take <= 0) return false;
      if (take > remain) take = remain;
      // 部分到账按原币比例折算到账币种，避免多入。
      arrivalAmount =
          cross ? round2(convert(take, srcCur, arriveCur)) : take;
    }
    if (take <= 0 || arrivalAmount <= 0) return false;
    final catName = category('${rec['catId'] ?? ''}')?.name ?? '';
    // 报销款优先入到本次选择 / 上次选中的卡片；没有则退回原支出账户
    final savedAcc = account(accountId ?? '') != null
        ? accountId!
        : '${rec['claimAccountId'] ?? ''}';
    final targetAcc =
        account(savedAcc) != null ? savedAcc : '${rec['accountId'] ?? ''}';
    if (account(targetAcc) != null) rec['claimAccountId'] = targetAcc;
    if (arriveCur != srcCur) rec['claimCurrency'] = arriveCur;
    addRecord({
      'type': 'income',
      'amount': arrivalAmount,
      'currency': arriveCur,
      'catId': 'claim',
      'accountId': targetAcc,
      'note':
          '报销 · ${('${rec['note'] ?? ''}').isEmpty ? catName : rec['note']}',
      'date': isoAt(DateTime.now()),
      'ledger': rec['ledger'],
      'excludeFromStats': rec['excludeFromStats'] == true,
      'extra': {'linkId': id},
    });
    // 跨币种到账：实际到账本币价值与报销原币本币价值之差 = 已实现汇兑损益。
    // noBalance 从属账单只进收支统计，不再改动账户余额（余额已由上面的
    // 报销收入按实际到账币种增加），避免重复扣款。同币种差额属于抹零/手续费，
    // 由到账附加费或手动金额处理，不在此生成汇兑账单。
    if (arriveCur != srcCur) {
      final base = baseCurrency();
      final srcBase = convert(take, srcCur, base);
      final arriveBase = convert(arrivalAmount, arriveCur, base);
      final diff = round2(arriveBase - srcBase);
      if (diff.abs() >= 0.01) {
        final gain = diff > 0;
        addRecord({
          'type': gain ? 'income' : 'expense',
          'amount': diff.abs(),
          'currency': base,
          'catId': gain ? 'other_i' : 'other',
          'accountId': targetAcc,
          'note': gain ? '汇兑收益 · 报销到账' : '汇兑损失 · 报销到账',
          'date': isoAt(DateTime.now()),
          'ledger': rec['ledger'],
          'excludeFromStats': rec['excludeFromStats'] == true,
          'excludeFromBudget': true,
          'extra': {
            'companionOf': id,
            'linkId': id,
            'fxPnl': true,
            'arrivalExtra': true,
            'noBalance': true,
          },
        });
      }
    }
    final next = round2(arrived + take);
    rec['claimArrivedAmount'] = next;
    // 追加到账批次明细（四类待到账统一格式，支持分批进不同卡/币种）
    final batches = (rec['arrivalBatches'] as List? ?? <dynamic>[])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    batches.add(<String, dynamic>{
      'amount': arrivalAmount,
      'currency': arriveCur,
      'sourceAmount': take,
      'accountId': targetAcc,
      'date': isoNow(),
    });
    rec['arrivalBatches'] = batches;
    if (round2(total - next) <= 0.005) {
      rec['claimStatus'] = 'done';
      rec['claimExpectedAt'] = '';
      rec['claimTarget'] = '';
    }
    return true;
  }

  /// 报销到账：生成一笔关联报销收入；退回非 done 时撤销该收入
  bool setClaim(String id, String status) {
    final rec = _rawRecord(id);
    if (rec == null || rec['type'] != 'expense') return false;
    if (status == 'done' && rec['refunded'] == true) return false;
    if (status == 'done' && rec['claimStatus'] != 'done') {
      if (!settleClaim(id)) return false;
    }
    if (status != 'done' && rec['claimStatus'] == 'done') {
      final linked = state.raw['records'] as List? ?? const [];
      for (final r in linked.toList()) {
        if (r is Map &&
            '${r['linkId'] ?? ''}' == id &&
            '${r['catId'] ?? ''}' == 'claim') {
          deleteRecord('${r['id']}');
        }
      }
    }
    rec['claimStatus'] = status;
    return true;
  }

  // ---------- 分期还款计划（对齐 buildPeriodicSchedule / periodicPayment） ----------

  List<PeriodicRow> buildPeriodicSchedule(Map<String, dynamic> p) {
    final n = math.max(0, _numOf(p['periods']));
    num principal = _numV(p['principal']);
    if (!(principal > 0)) principal = (_numV(p['amount'])) * (n == 0 ? 1 : n);
    final annual = math.max(0.0, (_numV(p['annualRate'])).toDouble());
    final rate = annual / 100 / 12;
    final method = '${p['repayMethod']}' == 'equalPrincipal'
        ? 'equalPrincipal'
        : 'equalPayment';
    if (n == 0 || !(principal > 0)) return <PeriodicRow>[];

    final rows = <PeriodicRow>[];
    num balance = round2(principal);
    // 余数规则：末期补差（默认）/ 首期补差
    final firstRule = '${p['remainderRule']}' == 'first';
    num fixedPay = 0;
    if (method == 'equalPayment') {
      if (rate > 0) {
        final pow = math.pow(1 + rate, n);
        fixedPay = round2(principal * rate * pow / (pow - 1));
      } else {
        fixedPay = round2(principal / n);
      }
    }
    final basePrincipal = round2(principal / n);
    // 等额本金：首期承担除不尽的余数
    final firstPrincipal = round2(principal - basePrincipal * (n - 1));
    // 等额本息：先算出默认末期尾差，首期补差时把这笔尾差放到第一期
    num firstPay = fixedPay;
    if (firstRule && method == 'equalPayment') {
      num b = round2(principal);
      for (var seq = 1; seq <= n; seq++) {
        final interest = round2(b * rate);
        num pp = seq == n ? b : round2(fixedPay - interest);
        pp = round2(math.max(0, math.min(pp, b)));
        if (seq == n) {
          pp = b;
          firstPay = round2(fixedPay + (round2(pp + interest) - fixedPay));
        }
        b = round2(b - pp);
      }
    }
    for (var seq = 1; seq <= n; seq++) {
      final interest = round2(balance * rate);
      num principalPart;
      if (method == 'equalPrincipal') {
        if (seq == n) {
          principalPart = balance;
        } else if (firstRule && seq == 1) {
          principalPart = firstPrincipal;
        } else {
          principalPart = math.min(basePrincipal, balance);
        }
      } else {
        principalPart =
            seq == n ? balance : (seq == 1 ? firstPay : fixedPay) - interest;
      }
      principalPart = round2(math.max(0, math.min(principalPart, balance)));
      if (seq == n) principalPart = balance;
      final payment = round2(principalPart + interest);
      rows.add(PeriodicRow(
        seq: seq,
        payment: payment,
        principal: principalPart,
        interest: interest,
        balance: round2(balance - principalPart),
      ));
      balance = round2(balance - principalPart);
    }
    return rows;
  }

  num periodicPayment(Map<String, dynamic> p, int seq) {
    final rows = buildPeriodicSchedule(p);
    // 每期手续费：计划级 feePerPeriod（计划币种），与本金/利息一起构成
    // 每期应还总额；缺省 0，老计划行为不变。
    final fee = _numV(p['feePerPeriod']);
    if (rows.isEmpty) return round2(_numV(p['amount']) + fee);
    final i = math.max(0, math.min(rows.length - 1, seq - 1));
    return round2(rows[i].payment + fee);
  }

  /// 剩余本金 = 全部未还、未作废期次的本金合计
  num periodicRemainingPrincipal(Map<String, dynamic> p) {
    var sum = 0.0;
    for (final inst in ensureInstallments(p)) {
      final st = '${inst['status'] ?? 'pending'}';
      // posted = 开始生成期数之前默认已入账的期次，不再计入剩余本金
      if (st == 'paid' || st == 'void' || st == 'posted') continue;
      sum += _numV(inst['principal']);
    }
    return round2(sum);
  }

  /// 期次状态：已存的 paid/void 原样返回；待还期过了还款日算逾期（派生，不落库）
  String installmentState(Map<String, dynamic> inst, {DateTime? today}) {
    final st = '${inst['status'] ?? 'pending'}';
    if (st != 'pending') return st;
    final due = DateTime.tryParse('${inst['dueDate'] ?? ''}');
    if (due == null) return st;
    final t = today ?? DateTime.now();
    final d0 = DateTime(due.year, due.month, due.day);
    final n0 = DateTime(t.year, t.month, t.day);
    return d0.isBefore(n0) ? 'overdue' : 'pending';
  }

  /// 预生成 / 补齐期次表。老数据按 paid 推定已还期，并按 periodicId+periodicSeq 回链流水。
  List<Map<String, dynamic>> ensureInstallments(Map<String, dynamic> p) {
    final existing = p['installments'];
    if (existing is List && existing.isNotEmpty) {
      final list = existing.whereType<Map<String, dynamic>>().toList();
      // 老数据里开始生成期数之前的期次是 skipped/void，这里统一迁移为「已入账」
      _applyBillStartSeq(p, list);
      return list;
    }
    final rows = buildPeriodicSchedule(p);
    final paid = math.max(0, _numOf(p['paid']));
    final feePerPeriod = _numV(p['feePerPeriod']);
    final list = <Map<String, dynamic>>[];
    for (final row in rows) {
      list.add(<String, dynamic>{
        'seq': row.seq,
        'dueDate': dayKey(periodicDueDate(p, row.seq)),
        'principal': row.principal,
        'interest': row.interest,
        // 每期手续费（此前硬编码 0，界面也没入口设置）
        'fee': feePerPeriod,
        'amount': round2(row.payment + feePerPeriod),
        'status': row.seq <= paid ? 'paid' : 'pending',
        'recordId': null,
      });
    }
    for (final r in records) {
      if ('${r.raw['periodicId'] ?? ''}' != '${p['id']}') continue;
      final seq = _numOf(r.raw['periodicSeq']);
      if (seq < 1 || seq > list.length) continue;
      // addRecord 会把 extra 里的字段平铺到账单项上
      // 权责发生模式到期入账的账单只表示「已入账」，不代表「已还款」
      final isAccrualBill = r.raw['installmentBill'] == true;
      final inst = list[seq - 1];
      if (isAccrualBill) {
        inst['billRecordId'] = r.id;
      } else {
        inst['recordId'] = r.id;
        if (r.raw['periodicSettle'] != true) inst['status'] = 'paid';
      }
    }
    _applyBillStartSeq(p, list);
    p['installments'] = list;
    p['status'] = '${p['status'] ?? 'active'}';
    return list;
  }

  /// 开始生成账单的期数：该期之前的期次，
  /// · 消费分期：视为「已还款」（分期从第 N 期开始记录，之前几期已经还过）；
  /// · 账单分期：视为「已入账」（欠款已在卡内，不代表已还）。
  /// 两者都保留在期次表里展示；改小期数后恢复为待还。
  void _applyBillStartSeq(
      Map<String, dynamic> p, List<Map<String, dynamic>> list) {
    final start = math.max(
        1, _numOf(p['billStartSeq']) == 0 ? 1 : _numOf(p['billStartSeq']));
    final consume = '${p['kind'] ?? 'bill'}' == 'consume';
    final beforeStatus = consume ? 'paid' : 'posted';
    final beforeFlag = consume ? 'paidBeforeStart' : 'postedBeforeStart';
    for (final inst in list) {
      final seq = _numOf(inst['seq']);
      final st = '${inst['status'] ?? 'pending'}';
      if (seq < start) {
        if (st == 'pending' ||
            (st == 'posted' && inst['postedBeforeStart'] == true) ||
            (st == 'paid' && inst['paidBeforeStart'] == true) ||
            (st == 'void' && inst['skipped'] == true)) {
          inst['status'] = beforeStatus;
          inst[beforeFlag] = true;
          // 期次类型切换时清掉另一种标记，避免来回切换残留
          if (consume) {
            inst['postedBeforeStart'] = false;
          } else {
            inst['paidBeforeStart'] = false;
          }
          inst['skipped'] = false;
        }
      } else if ((st == 'posted' && inst['postedBeforeStart'] == true) ||
          (st == 'paid' && inst['paidBeforeStart'] == true)) {
        inst['status'] = 'pending';
        inst['postedBeforeStart'] = false;
        inst['paidBeforeStart'] = false;
      }
    }
  }

  bool periodicHasPaid(Map<String, dynamic> p) =>
      ensureInstallments(p).any((x) => '${x['status']}' == 'paid');

  int periodicPaidCount(Map<String, dynamic> p) =>
      ensureInstallments(p).where((x) => '${x['status']}' == 'paid').length;

  /// 计划里第一期待还/逾期期次
  Map<String, dynamic>? nextPendingInstallment(Map<String, dynamic> p) {
    final list = ensureInstallments(p);
    for (final inst in list) {
      final st = installmentsRawState(inst);
      if (st == 'pending' || st == 'overdue') return inst;
    }
    return null;
  }

  String installmentsRawState(Map<String, dynamic> inst) =>
      '${inst['status'] ?? 'pending'}';

  num periodicTotalInterest(Map<String, dynamic> p) {
    var sum = 0.0;
    for (final row in buildPeriodicSchedule(p)) {
      sum += row.interest;
    }
    return round2(sum);
  }

  DateTime periodicStartDate(Map<String, dynamic> p) => _startDateOf(p);

  /// 第 seq 期的到期日：优先用首期日期；按月时取 dueDay（短月取月末），
  /// 按周时为每 7 天一期。
  DateTime periodicDueDate(Map<String, dynamic> p, int seq) {
    final start = periodicStartDate(p);
    final firstRaw = '${p['firstDueDate'] ?? ''}'.trim();
    DateTime? firstFixed;
    if (firstRaw.length >= 10) {
      firstFixed = DateTime.tryParse(firstRaw.substring(0, 10));
    }
    if ('${p['periodUnit'] ?? 'month'}' == 'week') {
      final first = firstFixed ?? DateTime(start.year, start.month, start.day);
      return first.add(Duration(days: 7 * (seq - 1)));
    }
    final day =
        math.max(1, math.min(31, _numOf(p['day']) == 0 ? 1 : _numOf(p['day'])));
    int dim(y, m) => DateTime(y, m + 1, 0).day;
    var first = firstFixed != null
        ? DateTime(firstFixed.year, firstFixed.month,
            math.min(firstFixed.day, dim(firstFixed.year, firstFixed.month)))
        : DateTime(start.year, start.month,
            math.min(day, dim(start.year, start.month)));
    if (firstFixed == null && first.isBefore(start)) {
      first = DateTime(start.year, start.month + 1, 1);
      first = DateTime(
          first.year, first.month, math.min(day, dim(first.year, first.month)));
    }
    final target = DateTime(first.year, first.month + (seq - 1), 1);
    return DateTime(target.year, target.month,
        math.min(day, dim(target.year, target.month)));
  }

  /// 分期账单落账时的统一入参：币种、账本、标签、报销状态、不计收支/预算
  /// 都沿用分期计划上的设置，避免每期单独再选一遍。
  Map<String, dynamic> _installmentRecordInput(
    Map<String, dynamic> p,
    int seq,
    String dateText,
    num amount,
    String cur, {
    String suffix = '',
    String? accountOverride,
    bool accrualBill = false,
  }) {
    final periods = _numOf(p['periods']);
    final label = '${p['name'] ?? ''}'
        '${periods > 0 ? '（分期 $seq/$periods）' : '（分期）'}$suffix';
    final remark = '${p['note'] ?? ''}'.trim();
    return <String, dynamic>{
      'type': '${p['type'] ?? 'expense'}',
      'amount': amount,
      'currency': cur,
      'catId': '${p['catId'] ?? ''}',
      'accountId': accountOverride ?? '${p['accountId'] ?? ''}',
      'note': remark.isEmpty ? label : '$label · $remark',
      'date': dateText,
      'ledger': '${p['ledger'] ?? state.ledger}',
      'tagIds': [for (final t in (p['tagIds'] as List? ?? const [])) '$t'],
      'excludeFromStats': p['excludeFromStats'] == true,
      'excludeFromBudget': p['excludeFromBudget'] == true,
      if (p['reimbursable'] == true) 'claimStatus': 'pending',
      'extra': <String, dynamic>{
        'periodicId': '${p['id']}',
        'periodicSeq': seq,
        if (accrualBill) 'installmentBill': true,
      },
    };
  }

  int periodicGenerated(Map<String, dynamic> p) {
    final periods = _numOf(p['periods']);
    final max = periods > 0 ? periods : (1 << 62);
    return math.max(
        0, math.min(max, math.max(_numOf(p['generated']), _numOf(p['paid']))));
  }

  List<Map<String, dynamic>> get periodicList => state.raw['periodic'] is List
      ? (state.raw['periodic'] as List)
          .whereType<Map<String, dynamic>>()
          .toList()
      : <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get periodicBillList =>
      state.raw['periodicBills'] is List
          ? (state.raw['periodicBills'] as List)
              .whereType<Map<String, dynamic>>()
              .toList()
          : <Map<String, dynamic>>[];

  /// 启动时 / 回到前台时调用：补记周期账单；老分期保持原到期自动记账。
  int runPeriodic({DateTime? at}) {
    final now = at ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var added = 0;

    // 老分期（未选择新记账模式）保持原有的到期自动记账；
    // 新分期走「期次 + 手动还款」模式，不再自动扣款。
    for (final p in periodicList) {
      // 封账账本只读：跳过其到期自动生成，避免封账后仍冒出新账单
      if (ledgerIsClosed('${p['ledger'] ?? state.ledger}')) continue;
      final mode = '${p['mode'] ?? 'legacy'}';
      if (mode != 'legacy') {
        final list = ensureInstallments(p);
        if (mode == 'accrual' &&
            p['enabled'] != false &&
            p['archived'] != true) {
          added += _billAccrualDue(p, list, today);
        }
        continue;
      }
      if (p['enabled'] != true || p['archived'] == true) continue;
      final periods = _numOf(p['periods']);
      var generated = periodicGenerated(p);
      if (periods > 0 && generated >= periods) {
        ensureInstallments(p);
        continue;
      }
      for (var guard = 0; guard < 60; guard++) {
        if (periods > 0 && generated >= periods) break;
        final seq = generated + 1;
        final due = periodicDueDate(p, seq);
        if (due.isAfter(today)) break;
        final dueKey = dayKey(due);
        final exists = records.any((r) {
          if ('${r.raw['periodicId'] ?? ''}' != '${p['id']}') return false;
          final seqRaw = r.raw['periodicSeq'];
          if (seqRaw != null) return _numOf(seqRaw) == seq;
          return r.monthKey == dueKey.substring(0, 7);
        });
        if (exists) {
          generated = math.max(generated, seq);
          p['generated'] = generated;
          p['paid'] = math.min(periods == 0 ? generated : periods,
              math.max(_numOf(p['paid']), generated));
          continue;
        }
        final acc = account('${p['accountId'] ?? ''}');
        final cur = acc?.currency ?? baseCurrency();
        final amount = round2(convert(periodicPayment(p, seq),
            '${p['currency'] ?? baseCurrency()}', cur));
        addRecord(
            _installmentRecordInput(p, seq, '${dueKey}T00:00', amount, cur));
        generated += 1;
        p['generated'] = generated;
        p['paid'] = math.min(periods == 0 ? generated : periods,
            math.max(_numOf(p['paid']), generated));
        added += 1;
      }
      ensureInstallments(p);
    }

    for (final p in periodicBillList) {
      // 封账账本只读：跳过其到期自动生成
      if (ledgerIsClosed('${p['ledger'] ?? state.ledger}')) continue;
      if (p['enabled'] == false) continue;
      if (!periodicBillMatches(p, now)) continue;
      final due = dayKey(now);
      final exists = records.any((r) {
        if ('${r.raw['periodicBillId'] ?? ''}' != '${p['id']}') return false;
        final d = r.raw['periodicDue'];
        if (d != null) return '$d' == due;
        return r.monthKey == ymOf(now);
      });
      if (exists) continue;
      final acc = account('${p['accountId'] ?? ''}');
      final cur = acc?.currency ?? baseCurrency();
      final amount = round2(convert(
          _numV(p['amount']), '${p['currency'] ?? baseCurrency()}', cur));
      addRecord({
        'type': '${p['type'] ?? 'expense'}',
        'amount': amount,
        'currency': cur,
        'catId': '${p['catId'] ?? ''}',
        'accountId': '${p['accountId'] ?? ''}',
        'note': '${p['name'] ?? ''}（周期账单）',
        'date': isoAt(now),
        // 周期规则记在哪个账本就落哪个账本（与分期计划口径一致）；
        // 老数据没有 ledger 字段时回退当前账本，保持原行为。
        'ledger': '${p['ledger'] ?? state.ledger}',
        'extra': {'periodicBillId': '${p['id']}', 'periodicDue': due},
      });
      added += 1;
    }
    return added;
  }

  /// 权责发生：到期（dueDate ≤ 今天）且未入账的期次生成消费/收入账单。
  /// 账单记在负债账户（未设置时退回扣款账户），正常计入收支与预算；
  /// 期次仍保持 pending / 逾期派生，直到用户执行还款。
  int _billAccrualDue(
      Map<String, dynamic> p, List<Map<String, dynamic>> list, DateTime today) {
    // 账单分期：欠款已记在信用卡余额里，不再逐期生成消费，避免重复计欠款。
    // 只有消费分期（权责发生）才需要到期把消费入账。
    if ('${p['kind'] ?? 'bill'}' == 'bill') return 0;
    final liabId = '${p['liabilityAccountId'] ?? ''}';
    final planCur = '${p['currency'] ?? baseCurrency()}';
    var added = 0;
    for (final inst in list) {
      if ('${inst['status'] ?? 'pending'}' != 'pending') continue;
      if ('${inst['billRecordId'] ?? ''}'.isNotEmpty) continue;
      final due = DateTime.tryParse('${inst['dueDate'] ?? ''}');
      if (due == null) continue;
      final d0 = DateTime(due.year, due.month, due.day);
      if (d0.isAfter(today)) continue;
      final accId = liabId.isNotEmpty ? liabId : '${p['accountId'] ?? ''}';
      final acc = account(accId);
      final cur = acc?.currency ?? baseCurrency();
      final amount = round2(convert(_numV(inst['amount']), planCur, cur));
      final rec = addRecord(_installmentRecordInput(
        p,
        _numOf(inst['seq']),
        '${inst['dueDate']}T00:00',
        amount,
        cur,
        accountOverride: accId,
        accrualBill: true,
      ));
      inst['billRecordId'] = rec.id;
      inst['billedAt'] = dayKey(today);
      added += 1;
    }
    return added;
  }

  /// 兼容旧入口：立即还下一期
  Record? runPeriodicNow(String id) => repayNextInstallment(id);

  Record? repayNextInstallment(String id) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    final inst = nextPendingInstallment(p);
    if (inst == null) return null;
    return repayInstallment(id, _numOf(inst['seq']));
  }

  /// 一键还款某一期：按记账模式生成流水并标记已还。
  /// · cash：生成收支流水，正常计入收支与预算
  /// · accrual：生成「扣款账户 ↔ 负债账户」划转，不计收支/预算
  Record? repayInstallment(String id, int seq, {String? date}) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    final inst = ensureInstallments(p)
        .cast<Map<String, dynamic>?>()
        .firstWhere((x) => _numOf(x?['seq']) == seq, orElse: () => null);
    if (inst == null) return null;
    final st = '${inst['status'] ?? 'pending'}';
    if (st == 'paid' || st == 'void' || st == 'posted') return null;

    final acc = account('${p['accountId'] ?? ''}');
    final cur = acc?.currency ?? baseCurrency();
    final planCur = '${p['currency'] ?? baseCurrency()}';
    final amount = round2(convert(_numV(inst['amount']), planCur, cur));
    final when = date ?? isoAt(DateTime.now());
    final mode = '${p['mode'] ?? 'cash'}';
    final periods = _numOf(p['periods']);

    Record? rec;
    final liabId = '${p['liabilityAccountId'] ?? ''}';
    final isBill = '${p['kind'] ?? 'bill'}' == 'bill';
    if (mode == 'accrual' && isBill) {
      // 账单分期：欠款已在信用卡余额中，还款 = 从还款账户转账到信用卡；
      // 利息当期先记到信用卡，本金由转账冲抵，卡内欠款正好减少本期本金。
      final payId = '${p['repayAccountId'] ?? ''}';
      if (payId.isEmpty) return null;
      final cardId = '${p['accountId'] ?? ''}';
      final cardCur = account(cardId)?.currency ?? baseCurrency();
      final payCur = account(payId)?.currency ?? baseCurrency();
      final interest =
          round2(convert(_numV(inst['interest']), planCur, cardCur));
      if (interest > 0) {
        addRecord(<String, dynamic>{
          'type': 'expense',
          'amount': interest,
          'currency': cardCur,
          'catId': '${p['catId'] ?? ''}',
          'accountId': cardId,
          'note': '${p['name'] ?? ''}（分期利息 $seq/$periods）',
          'date': when,
          'ledger': '${p['ledger'] ?? state.ledger}',
          'extra': <String, dynamic>{
            'periodicId': id,
            'periodicSeq': seq,
            'installmentInterest': true,
          },
        });
      }
      rec = addRecord(<String, dynamic>{
        'type': 'transfer',
        'amount': round2(convert(_numV(inst['amount']), planCur, payCur)),
        'currency': payCur,
        'accountId': payId,
        'toAccountId': cardId,
        'toCurrency': cardCur,
        'note': '${p['name'] ?? ''}（分期还款 $seq/$periods）',
        'date': when,
        'ledger': '${p['ledger'] ?? state.ledger}',
        'excludeFromStats': true,
        'excludeFromBudget': true,
        'extra': <String, dynamic>{
          'periodicId': id,
          'periodicSeq': seq,
          'installmentSettle': true,
        },
      });
    } else if (mode == 'accrual') {
      // 先确保这一期已经入账（提前还款时补记），再从扣款账户划转到负债账户
      final billId = '${inst['billRecordId'] ?? ''}';
      final billAccId = liabId.isNotEmpty ? liabId : '${p['accountId'] ?? ''}';
      Record? bill;
      if (billId.isEmpty) {
        final billAcc = account(billAccId);
        final billCur = billAcc?.currency ?? baseCurrency();
        final billAmt =
            round2(convert(_numV(inst['amount']), planCur, billCur));
        bill = addRecord(_installmentRecordInput(p, seq, when, billAmt, billCur,
            accountOverride: billAccId, accrualBill: true));
        inst['billRecordId'] = bill.id;
      }
      if (liabId.isNotEmpty && liabId != '${p['accountId'] ?? ''}') {
        // 信用卡欠款分期：账户与负债是同一张卡时不再生成自转自的划转
        final liab = account(liabId);
        final liabCur = liab?.currency ?? baseCurrency();
        final transfer =
            round2(convert(_numV(inst['amount']), planCur, liabCur));
        final receivable = '${p['type'] ?? 'expense'}' == 'income';
        rec = addRecord(<String, dynamic>{
          'type': 'transfer',
          'amount': transfer,
          'currency': liabCur,
          'accountId': receivable ? liabId : '${p['accountId'] ?? ''}',
          'toAccountId': receivable ? '${p['accountId'] ?? ''}' : liabId,
          'note': '${p['name'] ?? ''}（分期还款 $seq/$periods）· 负债划转',
          'date': when,
          'ledger': '${p['ledger'] ?? state.ledger}',
          'excludeFromStats': true,
          'excludeFromBudget': true,
          'extra': <String, dynamic>{
            'periodicId': id,
            'periodicSeq': seq,
            'installmentId': '${inst['dueDate']}',
            'installmentSettle': true,
          },
        });
      } else {
        rec = bill ?? index.byId[billId];
      }
    } else {
      rec = addRecord(_installmentRecordInput(p, seq, when, amount, cur));
    }
    inst['status'] = 'paid';
    if (rec != null) inst['recordId'] = rec.id;
    inst['paidAt'] = when;
    inst['paidAmount'] = amount;
    _syncLegacyCounters(p);
    return rec;
  }

  /// 提前结清：结剩余本金，剩余期次全部作废
  Record? settlePeriodic(String id) => settleInstallment(id);

  Record? settleInstallment(String id, {String? date}) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    final list = ensureInstallments(p);
    final pending = list
        .where((x) =>
            '${x['status']}' == 'pending' || '${x['status']}' == 'overdue')
        .toList();
    if (pending.isEmpty) return null;
    var remain = 0.0;
    for (final x in pending) {
      remain += _numV(x['principal']);
    }
    remain = round2(remain);
    final acc = account('${p['accountId'] ?? ''}');
    final cur = acc?.currency ?? baseCurrency();
    final planCur = '${p['currency'] ?? baseCurrency()}';
    final amount = round2(convert(remain, planCur, cur));
    final when = date ?? isoAt(DateTime.now());
    final mode = '${p['mode'] ?? 'cash'}';
    final liabId = '${p['liabilityAccountId'] ?? ''}';

    Record? rec;
    final isBill = '${p['kind'] ?? 'bill'}' == 'bill';
    if (mode == 'accrual' && isBill) {
      // 账单分期提前结清：剩余本金从还款账户转入信用卡；未还利息计一笔费用
      final payId = '${p['repayAccountId'] ?? ''}';
      if (payId.isEmpty) return null;
      final cardId = '${p['accountId'] ?? ''}';
      final cardCur = account(cardId)?.currency ?? baseCurrency();
      final payCur = account(payId)?.currency ?? baseCurrency();
      var interest = 0.0;
      var fee = 0.0;
      for (final x in pending) {
        // 只收「已到期未还」期次的利息与手续费（已发生的费用）；
        // 未来期次的利息在提前结清时免除，与界面「仅还剩余本金」的口径一致，
        // 否则用户看到的结清金额会比说明多出未来利息。
        if ('${x['status']}' == 'overdue') {
          interest += _numV(x['interest']);
          fee += _numV(x['fee']);
        }
      }
      interest = round2(convert(interest + fee, planCur, cardCur));
      if (interest > 0) {
        addRecord(<String, dynamic>{
          'type': 'expense',
          'amount': interest,
          'currency': cardCur,
          'catId': '${p['catId'] ?? ''}',
          'accountId': cardId,
          'note': '${p['name'] ?? ''}（提前结清利息）',
          'date': when,
          'ledger': '${p['ledger'] ?? state.ledger}',
          'extra': <String, dynamic>{
            'periodicId': id,
            'periodicSettleInterest': true,
          },
        });
      }
      rec = addRecord(<String, dynamic>{
        'type': 'transfer',
        'amount': round2(convert(remain, planCur, payCur)),
        'currency': payCur,
        'accountId': payId,
        'toAccountId': cardId,
        'toCurrency': cardCur,
        'note': '${p['name'] ?? ''}（提前结清）',
        'date': when,
        'ledger': '${p['ledger'] ?? state.ledger}',
        'excludeFromStats': true,
        'excludeFromBudget': true,
        'extra': <String, dynamic>{'periodicId': id, 'periodicSettle': true},
      });
    } else if (mode == 'accrual') {
      var unbilled = 0.0;
      for (final x in pending) {
        if ('${x['billRecordId'] ?? ''}'.isNotEmpty) continue;
        unbilled += _numV(x['principal']);
      }
      unbilled = round2(unbilled);
      final billAccId = liabId.isNotEmpty ? liabId : '${p['accountId'] ?? ''}';
      if (unbilled > 0) {
        final billAcc = account(billAccId);
        final billCur = billAcc?.currency ?? baseCurrency();
        final billAmt = round2(convert(unbilled, planCur, billCur));
        rec = addRecord(_installmentRecordInput(
            p, _numOf(pending.first['seq']), when, billAmt, billCur,
            suffix: '（提前结清）', accountOverride: billAccId, accrualBill: true));
      }
      if (liabId.isNotEmpty) {
        final liab = account(liabId);
        final liabCur = liab?.currency ?? baseCurrency();
        final receivable = '${p['type'] ?? 'expense'}' == 'income';
        final settleRec = addRecord(<String, dynamic>{
          'type': 'transfer',
          'amount': round2(convert(remain, planCur, liabCur)),
          'currency': liabCur,
          'accountId': receivable ? liabId : '${p['accountId'] ?? ''}',
          'toAccountId': receivable ? '${p['accountId'] ?? ''}' : liabId,
          'note': '${p['name'] ?? ''}（提前结清）· 负债划转',
          'date': when,
          'ledger': '${p['ledger'] ?? state.ledger}',
          'excludeFromStats': true,
          'excludeFromBudget': true,
          'extra': <String, dynamic>{'periodicId': id, 'periodicSettle': true},
        });
        rec = settleRec;
      }
    } else {
      rec = addRecord(_installmentRecordInput(
          p, _numOf(pending.first['seq']), when, amount, cur,
          suffix: '（提前结清）'));
    }
    for (final x in pending) {
      x['status'] = 'void';
    }
    p['status'] = 'settled';
    _syncLegacyCounters(p);
    return rec;
  }

  /// 退款 / 冲销：生成反向流水，剩余待还期作废
  Record? refundInstallment(String id, {num? amount, String? date}) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    final list = ensureInstallments(p);
    final planCur = '${p['currency'] ?? baseCurrency()}';
    final pending = list.where(
        (x) => '${x['status']}' == 'pending' || '${x['status']}' == 'overdue');
    var remain = 0.0;
    for (final x in pending) {
      remain += _numV(x['principal']);
    }
    if (remain <= 0.005) return null;
    // 退款不得超过剩余本金，否则会凭空生成超额退款流水并可能反复退款。
    final refund = round2(amount == null || amount <= 0
        ? remain
        : (amount > remain ? remain : amount));
    if (refund <= 0) return null;
    final acc = account('${p['accountId'] ?? ''}');
    final cur = acc?.currency ?? baseCurrency();
    final value = round2(convert(refund, planCur, cur));
    final mode = '${p['mode'] ?? 'cash'}';
    final liabId = '${p['liabilityAccountId'] ?? ''}';
    final type = '${p['type'] ?? 'expense'}';
    Record? rec;
    if (mode == 'accrual' && liabId.isNotEmpty) {
      final liab = account(liabId);
      final liabCur = liab?.currency ?? baseCurrency();
      // 反向冲销当初的入账流水：支出分期退回收款、收入分期退回支出
      rec = addRecord(<String, dynamic>{
        'type': type == 'expense' ? 'income' : 'expense',
        'amount': round2(convert(refund, planCur, liabCur)),
        'currency': liabCur,
        'catId': '${p['catId'] ?? ''}',
        'accountId': liabId,
        'note': '${p['name'] ?? ''}（分期退款冲销）',
        'date': date ?? isoAt(DateTime.now()),
        'ledger': '${p['ledger'] ?? state.ledger}',
        'extra': <String, dynamic>{'periodicId': id, 'periodicRefund': true},
      });
    } else {
      rec = addRecord(<String, dynamic>{
        'type': type == 'expense' ? 'income' : 'expense',
        'amount': value,
        'currency': cur,
        'catId': 'refund',
        'accountId': '${p['accountId'] ?? ''}',
        'note': '${p['name'] ?? ''}（分期退款）',
        'date': date ?? isoAt(DateTime.now()),
        'ledger': '${p['ledger'] ?? state.ledger}',
        'extra': <String, dynamic>{'periodicId': id, 'periodicRefund': true},
      });
    }
    // 全额退款：剩余期次作废；部分退款保留后续期次
    if (refund >= remain - 0.005) {
      for (final x in list) {
        if ('${x['status']}' == 'pending' || '${x['status']}' == 'overdue') {
          x['status'] = 'void';
        }
      }
      p['status'] = 'settled';
    } else {
      // 部分退款：从最早的待还期次起冲减本金并留痕，保证剩余本金同步减少，
      // 不会因为期次金额未更新而导致同一笔本金可反复退款。
      var left = refund;
      for (final x in pending) {
        if (left <= 0.005) break;
        final principal = round2(num.tryParse('${x['principal'] ?? 0}') ?? 0);
        if (principal <= 0) continue;
        final cut = left >= principal ? principal : left;
        x['principal'] = round2(principal - cut);
        x['refunded'] =
            round2((num.tryParse('${x['refunded'] ?? 0}') ?? 0) + cut);
        left = round2(left - cut);
        if (round2(num.tryParse('${x['principal']}') ?? 0) <= 0.005) {
          x['status'] = 'void';
        }
      }
    }
    _syncLegacyCounters(p);
    return rec;
  }

  /// 删除分期：有已还期只能归档
  bool deleteInstallment(String id) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null || periodicHasPaid(p)) return false;
    final related = records
        .where((r) => '${r.raw['periodicId'] ?? ''}' == id)
        .map((r) => r.id)
        .toList();
    for (final rid in related) {
      deleteRecord(rid);
    }
    final list = state.raw['periodic'] as List?;
    list?.removeWhere((e) => e is Map && '${e['id']}' == id);
    return true;
  }

  void _syncLegacyCounters(Map<String, dynamic> p) {
    final list = ensureInstallments(p);
    final paid = list.where((x) => '${x['status']}' == 'paid').length;
    p['paid'] = paid;
    p['generated'] =
        math.max(paid, math.min(_numOf(p['periods']), _numOf(p['generated'])));
    final allDone = list.isNotEmpty &&
        list.every((x) =>
            '${x['status']}' == 'paid' ||
            '${x['status']}' == 'void' ||
            '${x['status']}' == 'posted');
    if (allDone) p['status'] = 'settled';
  }

  Map<String, dynamic> addPeriodic(Map<String, dynamic> input) {
    final id = 'pr${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final kind = '${input['kind']}' == 'consume' ? 'consume' : 'bill';
    final periods = math.max(
        1, _numOf(input['periods']) == 0 ? 12 : _numOf(input['periods']));
    final principal = math.max(
        0,
        _numV(input['principal']) == 0
            ? _numV(input['amount']) * periods
            : _numV(input['principal']));
    final annualRate = math.max(0.0, (_numV(input['annualRate'])).toDouble());
    final method = '${input['repayMethod']}' == 'equalPrincipal'
        ? 'equalPrincipal'
        : 'equalPayment';
    final unit =
        '${input['periodUnit'] ?? 'month'}' == 'week' ? 'week' : 'month';
    final firstRaw = '${input['firstDueDate'] ?? ''}'.trim();
    final firstDueDate = firstRaw.length >= 10 ? firstRaw.substring(0, 10) : '';
    final firstDate = DateTime.tryParse(firstDueDate);
    final startRaw = '${input['startDate'] ?? ''}'.trim();
    final item = <String, dynamic>{
      'id': id,
      'name': '${input['name'] ?? ''}'.trim(),
      'type': '${input['type']}' == 'income' ? 'income' : 'expense',
      'catId': '${input['catId'] ?? ''}',
      'accountId': '${input['accountId'] ?? ''}',
      'liabilityAccountId': '${input['liabilityAccountId'] ?? ''}',
      // 账单分期的还款账户（每期从该账户转账到信用卡）
      'repayAccountId': '${input['repayAccountId'] ?? ''}',
      'day': firstDate != null
          ? firstDate.day
          : math.max(
              1,
              math.min(
                  31, _numOf(input['day']) == 0 ? 1 : _numOf(input['day']))),
      'enabled': input['enabled'] != false,
      'kind': kind,
      'currency': '${input['currency'] ?? baseCurrency()}',
      'ledger': '${input['ledger'] ?? state.ledger}',
      'note': '${input['note'] ?? ''}'.trim(),
      'tagIds': [for (final t in (input['tagIds'] as List? ?? const [])) '$t'],
      'reimbursable': input['reimbursable'] == true,
      'excludeFromStats': input['excludeFromStats'] == true,
      'excludeFromBudget': input['excludeFromBudget'] == true,
      'periodUnit': unit,
      'firstDueDate': firstDueDate,
      'billStartSeq': math.max(
          1,
          math.min(
              periods,
              _numOf(input['billStartSeq']) == 0
                  ? 1
                  : _numOf(input['billStartSeq']))),
      'archived': false,
      'status': 'active',
      'periods': periods,
      'paid': 0,
      'generated': 0,
      'principal': principal,
      'annualRate': annualRate,
      'repayMethod': method,
      'remainderRule':
          '${input['remainderRule']}' == 'first' ? 'first' : 'last',
      'startDate': startRaw.isEmpty
          ? (firstDueDate.isEmpty ? dayKey(DateTime.now()) : firstDueDate)
          : startRaw,
      'amount': _numV(input['amount']),
      // 每期手续费（计划币种）：与本金/利息一起构成每期应还
      'feePerPeriod': math.max(0, _numV(input['feePerPeriod'])),
      'installments': <dynamic>[],
    };
    // 只有明确选择新记账模式时才写 mode；缺省保持 legacy（老数据到期自动记账）
    if (input['mode'] != null) {
      item['mode'] = '${input['mode']}' == 'accrual' ? 'accrual' : 'cash';
    }
    final rows = buildPeriodicSchedule(item);
    item['amount'] = rows.isEmpty ? _numV(input['amount']) : rows.first.payment;
    item['totalInterest'] = periodicTotalInterest(item);
    final list =
        state.raw['periodic'] as List? ?? (state.raw['periodic'] = <dynamic>[]);
    list.add(item);
    if (item['mode'] != null) ensureInstallments(item);
    return item;
  }

  Map<String, dynamic>? updatePeriodic(String id, Map<String, dynamic> patch) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    var scheduleChanged = false;
    if (patch['name'] != null)
      p['name'] = '${patch['name']}'.trim().isEmpty
          ? p['name']
          : '${patch['name']}'.trim();
    if (patch['kind'] != null)
      p['kind'] = '${patch['kind']}' == 'consume' ? 'consume' : 'bill';
    if (patch['day'] != null) {
      p['day'] = math.max(1,
          math.min(31, _numOf(patch['day']) == 0 ? 1 : _numOf(patch['day'])));
      scheduleChanged = true;
    }
    if (patch['catId'] != null) p['catId'] = '${patch['catId']}';
    if (patch.containsKey('accountId'))
      p['accountId'] = '${patch['accountId'] ?? ''}';
    if (patch.containsKey('liabilityAccountId')) {
      p['liabilityAccountId'] = '${patch['liabilityAccountId'] ?? ''}';
    }
    if (patch.containsKey('repayAccountId')) {
      p['repayAccountId'] = '${patch['repayAccountId'] ?? ''}';
    }
    if (patch['type'] != null)
      p['type'] = '${patch['type']}' == 'income' ? 'income' : 'expense';
    if (patch['principal'] != null) {
      p['principal'] = math.max(0, _numV(patch['principal']));
      scheduleChanged = true;
    }
    if (patch['annualRate'] != null) {
      p['annualRate'] = math.max(0.0, (_numV(patch['annualRate'])).toDouble());
      scheduleChanged = true;
    }
    if (patch['feePerPeriod'] != null) {
      // 每期手续费：影响未还期次的 fee/amount，按重建未还期次处理
      p['feePerPeriod'] =
          math.max(0.0, (_numV(patch['feePerPeriod'])).toDouble());
      scheduleChanged = true;
    }
    if (patch['repayMethod'] != null) {
      p['repayMethod'] = '${patch['repayMethod']}' == 'equalPrincipal'
          ? 'equalPrincipal'
          : 'equalPayment';
      scheduleChanged = true;
    }
    if (patch['remainderRule'] != null) {
      p['remainderRule'] =
          '${patch['remainderRule']}' == 'first' ? 'first' : 'last';
      scheduleChanged = true;
    }
    if (patch['periods'] != null) {
      p['periods'] = math.max(1, _numOf(patch['periods']));
      scheduleChanged = true;
    }
    if (patch['paid'] != null)
      p['paid'] =
          math.max(0, math.min(_numOf(p['periods']), _numOf(patch['paid'])));
    if (patch['currency'] != null) p['currency'] = '${patch['currency']}';
    if (patch['ledger'] != null) p['ledger'] = '${patch['ledger']}';
    if (patch['note'] != null) p['note'] = '${patch['note']}'.trim();
    if (patch['tagIds'] != null) {
      p['tagIds'] = [
        for (final t in (patch['tagIds'] as List? ?? const [])) '$t'
      ];
    }
    if (patch['reimbursable'] != null)
      p['reimbursable'] = patch['reimbursable'] == true;
    if (patch['excludeFromStats'] != null) {
      p['excludeFromStats'] = patch['excludeFromStats'] == true;
    }
    if (patch['excludeFromBudget'] != null) {
      p['excludeFromBudget'] = patch['excludeFromBudget'] == true;
    }
    if (patch['enabled'] != null) p['enabled'] = patch['enabled'] == true;
    if (patch['periodUnit'] != null) {
      p['periodUnit'] = '${patch['periodUnit']}' == 'week' ? 'week' : 'month';
      scheduleChanged = true;
    }
    if (patch['firstDueDate'] != null) {
      final raw = '${patch['firstDueDate']}'.trim();
      final first = raw.length >= 10 ? raw.substring(0, 10) : '';
      p['firstDueDate'] = first;
      final d = DateTime.tryParse(first);
      if (d != null) {
        p['day'] = d.day;
        p['startDate'] = first;
      }
      scheduleChanged = true;
    }
    if (patch['billStartSeq'] != null) {
      p['billStartSeq'] = math.max(
          1, math.min(_numOf(p['periods']), _numOf(patch['billStartSeq'])));
      _applyBillStartSeq(p, ensureInstallments(p));
    }
    if (patch['mode'] != null) {
      p['mode'] = '${patch['mode']}' == 'accrual' ? 'accrual' : 'cash';
      scheduleChanged = true;
    }
    final rows = buildPeriodicSchedule(p);
    p['amount'] = rows.isEmpty ? (p['amount'] ?? 0) : rows.first.payment;
    p['totalInterest'] = periodicTotalInterest(p);
    p['generated'] = math.min(_numOf(p['periods']),
        math.max(_numOf(p['generated']), _numOf(p['paid'])));
    if (scheduleChanged) {
      // 已还过的期次不能被重排，保留原期次表；未还过的才按新参数重算
      final hadPaid = periodicHasPaid(p);
      if (!hadPaid) {
        p['installments'] = <dynamic>[];
        p['status'] = 'active';
      }
    }
    if (p['mode'] != null) ensureInstallments(p);
    return p;
  }

  bool setInstallmentArchived(String id, bool archived) {
    final p = periodicList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return false;
    p['archived'] = archived;
    return true;
  }

  bool removePeriodic(String id) {
    final list = state.raw['periodic'] as List?;
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    return list.length < before;
  }

  int periodicDoneThisMonth(String id, String month) => records
      .where((r) => '${r.raw['periodicId'] ?? ''}' == id && r.monthKey == month)
      .length;

  // ---------- 固定周期账单 ----------

  /// 某日是否命中周期规则（freq：day 每 N 天 / week 每 N 周周 X / month 每 N 月 X 号）
  bool periodicBillMatches(Map<String, dynamic> p, DateTime date) {
    final freq = '${p['freq'] ?? 'month'}';
    final interval =
        math.max(1, _numOf(p['interval']) == 0 ? 1 : _numOf(p['interval']));
    final start = _startDateOf(p);
    final d0 = DateTime(date.year, date.month, date.day);
    if (d0.isBefore(start)) return false;
    final days = d0.difference(start).inDays;
    if (freq == 'day') return days % interval == 0;
    if (freq == 'week') {
      // Dart weekday 1=Mon..7=Sun；JS getDay 0=Sun..6=Sat
      final jsWeekday = d0.weekday % 7;
      if (jsWeekday != (math.max(0, math.min(6, _numOf(p['weekday'])))))
        return false;
      return (days / 7).floor() % interval == 0;
    }
    // day 支持 1~31：超过当月天数时按「当月最后一天」命中（31 即每月月末，30 遇 2 月取 2 月末）
    final day =
        math.min(31, math.max(1, _numOf(p['day']) == 0 ? 1 : _numOf(p['day'])));
    final dim = DateTime(d0.year, d0.month + 1, 0).day;
    if (d0.day != math.min(day, dim)) return false;
    final months = (d0.year - start.year) * 12 + (d0.month - start.month);
    return months % interval == 0;
  }

  DateTime? periodicBillNext(Map<String, dynamic> p) {
    final today = DateTime.now();
    for (var i = 0; i < 400; i++) {
      final d = DateTime(today.year, today.month, today.day + i);
      if (periodicBillMatches(p, d)) return d;
    }
    return null;
  }

  Record? runPeriodicBillNow(String id) {
    final p = periodicBillList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    final acc = account('${p['accountId'] ?? ''}');
    final cur = acc?.currency ?? baseCurrency();
    return addRecord({
      'type': '${p['type'] ?? 'expense'}',
      'amount': round2(convert(
          _numV(p['amount']), '${p['currency'] ?? baseCurrency()}', cur)),
      'currency': cur,
      'catId': '${p['catId'] ?? ''}',
      'accountId': '${p['accountId'] ?? ''}',
      'note': '${p['name'] ?? ''}（周期账单）',
      'date': isoAt(DateTime.now()),
      'ledger': '${p['ledger'] ?? state.ledger}',
      'extra': {'periodicBillId': id, 'periodicDue': dayKey(DateTime.now())},
    });
  }

  Map<String, dynamic> addPeriodicBill(Map<String, dynamic> input) {
    final freq = '${input['freq']}' == 'day' || '${input['freq']}' == 'week'
        ? '${input['freq']}'
        : 'month';
    final item = <String, dynamic>{
      'id': 'pb${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': '${input['name'] ?? ''}'.trim(),
      'amount': _numV(input['amount']),
      'type': '${input['type']}' == 'income' ? 'income' : 'expense',
      'catId': '${input['catId'] ?? ''}',
      'accountId': '${input['accountId'] ?? ''}',
      'freq': freq,
      'interval': math.max(
          1, _numOf(input['interval']) == 0 ? 1 : _numOf(input['interval'])),
      'weekday': math.max(0, math.min(6, _numOf(input['weekday']))),
      'day': math.max(1,
          math.min(31, _numOf(input['day']) == 0 ? 1 : _numOf(input['day']))),
      'startDate': '${input['startDate'] ?? ''}'.isEmpty
          ? dayKey(DateTime.now())
          : '${input['startDate']}',
      'enabled': input['enabled'] != false,
      'currency': baseCurrency(),
      // 周期规则的账本归属：在哪个账本建就记哪个账本，
      // 生成账单时按它落账，切账本执行也不会记串。
      'ledger': '${input['ledger'] ?? state.ledger}',
    };
    final list = state.raw['periodicBills'] as List? ??
        (state.raw['periodicBills'] = <dynamic>[]);
    list.add(item);
    return item;
  }

  Map<String, dynamic>? updatePeriodicBill(
      String id, Map<String, dynamic> patch) {
    final p = periodicBillList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    if (patch['name'] != null) p['name'] = '${patch['name']}'.trim();
    if (patch['amount'] != null) p['amount'] = _numV(patch['amount']);
    if (patch['type'] != null)
      p['type'] = '${patch['type']}' == 'income' ? 'income' : 'expense';
    if (patch['catId'] != null) p['catId'] = '${patch['catId']}';
    if (patch.containsKey('accountId'))
      p['accountId'] = '${patch['accountId'] ?? ''}';
    if (patch['day'] != null)
      p['day'] = math.max(1, math.min(31, _numOf(patch['day'])));
    final prevFreq = '${p['freq'] ?? 'month'}';
    if (patch['freq'] != null) {
      p['freq'] = '${patch['freq']}' == 'day' || '${patch['freq']}' == 'week'
          ? '${patch['freq']}'
          : 'month';
    }
    if (patch['interval'] != null)
      p['interval'] = math.max(1, _numOf(patch['interval']));
    if (patch['weekday'] != null)
      p['weekday'] = math.max(0, math.min(6, _numOf(patch['weekday'])));
    if (p['freq'] != prevFreq) p['startDate'] = dayKey(DateTime.now());
    if (patch['enabled'] != null) p['enabled'] = patch['enabled'] == true;
    if (patch['ledger'] != null) p['ledger'] = '${patch['ledger']}';
    return p;
  }

  bool removePeriodicBill(String id) {
    final list = state.raw['periodicBills'] as List?;
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    return list.length < before;
  }

  int periodicBillDoneThisMonth(String id, String month) => records
      .where((r) =>
          '${r.raw['periodicBillId'] ?? ''}' == id && r.monthKey == month)
      .length;

  // ---------- 存钱计划 ----------

  List<Map<String, dynamic>> get savingList => state.raw['savingPlans'] is List
      ? (state.raw['savingPlans'] as List)
          .whereType<Map<String, dynamic>>()
          .toList()
      : <Map<String, dynamic>>[];

  Map<String, dynamic> addSavingPlan(Map<String, dynamic> input) {
    final item = <String, dynamic>{
      'id': 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'name': '${input['name'] ?? ''}'.trim(),
      'icon': '${input['icon'] ?? 'assets/icons/ui_save_drop.webp'}',
      'target': _numV(input['target']) == 0 ? 1 : _numV(input['target']),
      'saved': 0,
      'note': '${input['note'] ?? ''}',
      'method': '${input['method'] ?? 'target'}',
      'start': '${input['start'] ?? ''}'.isEmpty
          ? dayKey(DateTime.now())
          : '${input['start']}',
      'days': _numOf(input['days']) == 0 ? 365 : _numOf(input['days']),
      'base': _numV(input['base']),
      'accountId': input['accountId'] == null ? null : '${input['accountId']}',
      'currency': baseCurrency(),
      'archived': false,
      'deposits': <dynamic>[],
    };
    final list = state.raw['savingPlans'] as List? ??
        (state.raw['savingPlans'] = <dynamic>[]);
    list.add(item);
    return item;
  }

  Map<String, dynamic>? updatePlan(String id, Map<String, dynamic> patch) {
    final p = savingList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return null;
    if (patch['name'] != null) p['name'] = '${patch['name']}';
    if (patch['target'] != null) p['target'] = _numV(patch['target']);
    if (patch['note'] != null) p['note'] = '${patch['note']}';
    if (patch['icon'] != null) p['icon'] = '${patch['icon']}';
    if (patch['method'] != null) p['method'] = '${patch['method']}';
    if (patch['days'] != null) p['days'] = _numOf(patch['days']);
    return p;
  }

  bool setPlanArchived(String id, bool archived) {
    final p = savingList
        .where((x) => '${x['id']}' == id)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (p == null) return false;
    p['archived'] = archived;
    return true;
  }

  bool removePlan(String id) {
    final list = state.raw['savingPlans'] as List?;
    if (list == null) return false;
    final before = list.length;
    list.removeWhere((e) => e is Map && '${e['id']}' == id);
    if (list.length == before) return false;
    // 存入流水上的计划引用要一起清：计划没了，留着就是悬空 id，
    // 以后再删这笔流水会去一个不存在的计划里找 deposits。流水本身保留
    // （钱确实转过、账户余额不动），只摘掉关联标记。
    for (final r in records) {
      if ('${r.raw['savingPlanId'] ?? ''}' == id) {
        r.raw.remove('savingPlanId');
      }
    }
    return true;
  }

  /// 存入：以转账从普通账户转入「存钱账户」，并累计计划 saved
  Record? deposit(String planId, num amount, String accountId) {
    final plan = savingList
        .where((x) => '${x['id']}' == planId)
        .cast<Map<String, dynamic>?>()
        .firstOrNull;
    if (plan == null || !(amount > 0)) return null;
    final from = account(accountId);
    if (from == null || from.id == 'saving') return null;
    final planCur = '${plan['currency'] ?? baseCurrency()}';
    final fromAmt = round2(convert(amount, planCur,
        from.currency.isEmpty ? baseCurrency() : from.currency));
    if (!(fromAmt > 0)) return null;
    if (account('saving') == null) {
      final accounts = state.raw['accounts'] as List? ??
          (state.raw['accounts'] = <dynamic>[]);
      accounts.add(<String, dynamic>{
        'id': 'saving',
        'name': '存钱账户',
        'icon': 'svg:piggy',
        'type': 'invest',
        'balance': 0,
        'sub': '存钱计划累计',
        'currency': from.currency.isEmpty ? baseCurrency() : from.currency,
      });
    }
    final depositId =
        'd${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    final rec = addRecord({
      'type': 'transfer',
      'amount': fromAmt,
      'currency': from.currency.isEmpty ? baseCurrency() : from.currency,
      'catId': 'transfer',
      'accountId': accountId,
      'toAccountId': 'saving',
      'note': '存入 · ${plan['name']}',
      'date': isoAt(DateTime.now()),
      'extra': {
        'savingPlanId': planId,
        'depositId': depositId,
        'savingAmount': round2(amount),
      },
    });
    final deposits =
        plan['deposits'] as List? ?? (plan['deposits'] = <dynamic>[]);
    deposits.insert(0, <String, dynamic>{
      'id': depositId,
      'amount': round2(amount),
      'date': dayKey(DateTime.now()),
      'planId': planId,
    });
    // plan.saved 由 StoreWrite._apply 根据 savingAmount 实时增减（与 Web 一致），
    // 删除这笔转账时也会自动回退进度，这里不重复累加。
    return rec;
  }

  /// 自动存钱：到设定日且本月未自动存过，从绑定账户扣款
  int runAutoSaving({DateTime? at}) {
    final now = at ?? DateTime.now();
    final month = ymOf(now);
    final day = now.day;
    var changed = 0;
    for (final p in savingList) {
      if (p['archived'] == true) continue;
      // 封账账本只读：跳过自动存入，避免生成新账单
      if (ledgerIsClosed('${p['ledger'] ?? state.ledger}')) continue;
      final auto = p['auto'];
      if (auto is! Map) continue;
      if (auto['enabled'] != true) continue;
      final amount = _numV(auto['amount']);
      final autoDay = _numOf(auto['day']);
      if (!(amount > 0) || autoDay == 0) continue;
      if ('${p['lastAuto']}' == month || day < autoDay) continue;
      final accId = '${auto['accountId'] ?? ''}';
      final acc = account(accId);
      if (acc == null || acc.id == 'saving') continue;
      final need = convert(amount, '${p['currency'] ?? baseCurrency()}',
          acc.currency.isEmpty ? baseCurrency() : acc.currency);
      if (acc.balance < need) continue;
      if (deposit('${p['id']}', amount, accId) != null) {
        p['lastAuto'] = month;
        changed += 1;
      }
    }
    return changed;
  }

  // ---------- 搜索 ----------

  /// 按备注 / 分类名 / 账户名 / 标签名 / 金额匹配
  ///
  /// 性能：分类 / 账户 / 标签的 id 索引在循环外取一次。
  /// 原来每条记录都 `state.tags.where(...)` 扫全量标签、`category()` /
  /// `account()` 各线性扫一遍，3000 条账单 × 每条几十次比较 = 搜索输入卡顿。
  List<Record> searchRecords(String keyword, {String? month}) {
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty) return <Record>[];
    final catById = state.categoryById;
    final accById = state.accountById;
    final tagById = state.tagById;
    return currentLedgerRecords().where((r) {
      if (month != null && r.monthKey != month) return false;
      if (r.note.toLowerCase().contains(q)) return true;
      if (r.amount.toString().contains(q)) return true;
      final c = catById[r.catId];
      if (c != null && c.name.toLowerCase().contains(q)) return true;
      final a = accById[r.accountId];
      if (a != null && a.name.toLowerCase().contains(q)) return true;
      for (final tid in r.tagIds) {
        final t = tagById[tid];
        if (t != null && t.name.toLowerCase().contains(q)) return true;
      }
      return false;
    }).toList();
  }

  // ---------- 内部工具 ----------

  Map<String, dynamic>? _rawRecord(String id) {
    final list = state.raw['records'] as List? ?? const [];
    for (final r in list) {
      if (r is Map<String, dynamic> && '${r['id']}' == id) return r;
      if (r is Map && '${r['id']}' == id) return r.cast<String, dynamic>();
    }
    return null;
  }
}

class PeriodicRow {
  final int seq;
  final num payment;
  final num principal;
  final num interest;
  final num balance;
  PeriodicRow({
    required this.seq,
    required this.payment,
    required this.principal,
    required this.interest,
    required this.balance,
  });
}
