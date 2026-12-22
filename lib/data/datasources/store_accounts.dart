part of 'store.dart';

extension StoreAccounts on Store {
  /// ---- P4：账户增删改 ----
  Account addAccount(Map<String, dynamic> input) {
    final type = '${input['type'] ?? 'fund'}';
    final currency = '${input['currency'] ?? baseCurrency()}';
    final limit = num.tryParse('${input['limit'] ?? 0}') ?? 0;
    final bal = round2(num.tryParse('${input['balance'] ?? 0}') ?? 0);
    // 多币种：入参带 subs 时用之，并保证第一条是主币种且与 currency/balance 镜像一致
    final multiCur = input['multiCur'] == true;
    List<Map<String, dynamic>>? subs;
    final rawSubs = input['subs'];
    if (multiCur && rawSubs is List && rawSubs.isNotEmpty) {
      subs = [
        for (final e in rawSubs)
          if (e is Map)
            <String, dynamic>{
              'code': '${e['code'] ?? currency}',
              'balance': round2(num.tryParse('${e['balance'] ?? 0}') ?? 0),
            }
      ];
    }
    // Windows 下时钟精度较粗，连续创建账户可能拿到同一微秒，必须去重
    final baseId =
        'a${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    var accId = baseId;
    var dup = 0;
    while (state.accounts.any((x) => x.id == accId)) {
      dup++;
      accId = '${baseId}_$dup';
    }
    final raw = <String, dynamic>{
      'id': accId,
      'name': '${input['name'] ?? ''}'.trim(),
      'note': '${input['note'] ?? ''}',
      'icon': input['icon'] ?? 'assets/icons/acc_debit.webp',
      'type': type,
      'typeName': input['typeName'] ?? '',
      'bank': input['bank'] ?? '',
      'balance': bal,
      'currency': currency,
      // 银行卡号从别处复制时常带空格/换行，统一去掉
      'cardNo': '${input['cardNo'] ?? ''}'.replaceAll(RegExp(r'\s+'), ''),
      // 信用卡安全信息：CVV 只留数字，有效期统一 MM/YY；其他账户类型不落库
      if (type == 'credit')
        'cvv': '${input['cvv'] ?? ''}'.replaceAll(RegExp(r'\D'), ''),
      if (type == 'credit') 'cardExpiry': '${input['cardExpiry'] ?? ''}'.trim(),
      'includeInNet': input['includeInNet'] != false,
      'hidden': input['hidden'] == true,
      'selectable': input['selectable'] != false,
      'ledger': input['ledger'] == null ? '' : '${input['ledger']}'.trim(),
      'limit': type == 'credit' ? limit : null,
      'limits': type == 'credit' && limit > 0 ? {currency: limit} : null,
      'limitGroup':
          type == 'credit' ? '${input['limitGroup'] ?? ''}'.trim() : '',
      'region': (input['region'] == 'hk' || input['region'] == 'cn')
          ? input['region']
          : '',
      'multiCur': multiCur,
      'singleCurrency': input['singleCurrency'] == true,
      // 多币种拆分组：同一次拆分产生的账户共享同一 id，删除时同组一起删
      if ((input['splitGroup'] ?? '').toString().isNotEmpty)
        'splitGroup': '${input['splitGroup']}',
      if (subs != null) 'subs': subs,
      'billDay': num.tryParse('${input['billDay'] ?? 0}') ?? 0,
      'dueDay': num.tryParse('${input['dueDay'] ?? 0}') ?? 0,
      'billInPeriod': type == 'credit' && input['billInPeriod'] == true,
      'counterparty': (type == 'receivable' || type == 'payable')
          ? '${input['counterparty'] ?? ''}'.trim()
          : '',
      'dueDate': (type == 'receivable' || type == 'payable')
          ? '${input['dueDate'] ?? ''}'
          : '',
      // 表单提交但此前未被落库的字段：押金（充值卡）、FPS ID、Reward+ 来源账户
      if (input['deposit'] != null)
        'deposit': round2(num.tryParse('${input['deposit']}') ?? 0),
      'fpsId': '${input['fpsId'] ?? ''}'.trim(),
      if (input['rcSourceAccountIds'] is List)
        'rcSourceAccountIds': [
          for (final e in input['rcSourceAccountIds'] as List) '$e'
        ],
      'sub': type == 'credit'
          ? '信用额度 ${_curSymbol(currency)}${_numText(limit)}'
          : (input['note'] ?? '自定义账户'),
    };
    final list =
        state.raw['accounts'] as List? ?? (state.raw['accounts'] = <dynamic>[]);
    list.add(raw);
    final created = Account(raw);
    // 只有从「新增账户」表单进来的才留首笔记录，导入/测试造数据不受影响
    if (input['openingRecord'] == true && created.type != 'benefit') {
      _recordAccountOpening(created);
    }
    return created;
  }

  /// 编辑账户时改余额：按币种把差额记成「余额调整」，不直接覆盖余额。
  void applyBalanceTargets(Account acc, Map<String, double> targets) {
    final subs = accSubs(acc);
    for (final e in targets.entries) {
      CurrencySub? hit;
      for (final s in subs) {
        if (s.code == e.key) {
          hit = s;
          break;
        }
      }
      if (hit == null) continue;
      final diff = round2(e.value - hit.balance);
      if (diff.abs() < 0.005) continue;
      addBalanceAdjustment(acc, hit.code, diff);
    }
  }

  /// 编辑账户：只改传进来的字段，未传的保持原值
  bool updateAccount(String id, Map<String, dynamic> patch) {
    final a = account(id);
    if (a == null) return false;
    for (final e in patch.entries) {
      if (e.value == null) continue;
      // 卡号不论新增还是编辑都去掉空格（复制粘贴常带空格）
      if (e.key == 'cardNo') {
        a.raw[e.key] = '${e.value}'.replaceAll(RegExp(r'\s+'), '');
      } else if (e.key == 'cvv') {
        a.raw[e.key] = '${e.value}'.replaceAll(RegExp(r'\D'), '');
      } else if (e.key == 'cardExpiry') {
        a.raw[e.key] = '${e.value}'.trim();
      } else {
        a.raw[e.key] = e.value;
      }
    }
    if (patch.containsKey('balance')) {
      final v = round2(num.tryParse('${patch['balance']}') ?? 0);
      a.raw['balance'] = v;
      final subs = accSubs(a);
      if (subs.isNotEmpty) subs.first.balance = v;
    }
    if (patch.containsKey('limit') || patch.containsKey('currency')) {
      final cur = '${a.raw['currency'] ?? baseCurrency()}';
      final limit = num.tryParse('${a.raw['limit'] ?? 0}') ?? 0;
      if (a.type == 'credit' && limit > 0) a.raw['limits'] = {cur: limit};
      a.raw['sub'] = a.type == 'credit'
          ? '信用额度 ${_curSymbol(cur)}${_numText(limit)}'
          : '${a.raw['note'] ?? '自定义账户'}';
    }
    // Reward+ 的计算来源账户 / 2027 特别奖赏登记日变了：重算未到账信用卡消费
    // 的积分归属与 2027 内地特别奖赏，让勾选 / 登记立即生效。
    if (a.type == 'rc' &&
        (patch.containsKey('rcSourceAccountIds') ||
            patch.containsKey('rcMainland2027RegDate'))) {
      recomputeRcForSourceAccounts();
    }
    return true;
  }

  /// 编辑账户保存（带余额留痕）：表单里的余额是**目标值**，
  /// 差额通过「余额调整」流水记账，而不是直接覆盖余额。
  ///
  /// 所有编辑入口（账户详情 / 账户管理 / 隐藏账户页）统一走这里，
  /// 否则从隐藏账户页改余额会绕过调整流水，统计与明细对不上。
  bool updateAccountWithBalanceTrace(String id, Map<String, dynamic> patch) {
    final acc = account(id);
    if (acc == null) return false;
    final current = <String, double>{
      for (final s in accSubs(acc)) s.code: s.balance.toDouble(),
    };
    final targets = <String, double>{};
    final subs = patch['subs'];
    if (subs is List && subs.isNotEmpty) {
      for (final s in subs) {
        if (s is! Map) continue;
        final code = '${s['code'] ?? acc.currency}';
        targets[code] = (s['balance'] as num?)?.toDouble() ?? 0;
        // 先把表单里的目标余额换回当前值，避免 updateAccount 直接覆盖
        s['balance'] = current[code] ?? 0;
      }
      patch['balance'] = current[acc.currency] ?? 0;
    } else if (patch.containsKey('balance')) {
      final code = '${patch['currency'] ?? acc.currency}';
      targets[code] = (patch['balance'] as num?)?.toDouble() ?? 0;
      patch['balance'] = current[code] ?? 0;
    }
    final ok = updateAccount(id, patch);
    if (ok && targets.isNotEmpty) applyBalanceTargets(acc, targets);
    return ok;
  }

  void setAccountHidden(String id, bool hidden) {
    final a = account(id);
    if (a != null) a.raw['hidden'] = hidden;
  }

  /// 资产管理偏好写入（对齐 Web openAssetSheet 的开关与优先账户）
  void setAssetSetting(String key, dynamic value) =>
      state.settings.raw[key] = value;

  /// 与 id 同属一个多币种拆分组的账户（含自身）。无 splitGroup 时只返回自身。
  List<Account> splitGroupOf(String id) {
    final a = account(id);
    if (a == null) return const [];
    final g = a.splitGroup;
    if (g.isEmpty) return [a];
    return state.accounts.where((x) => x.splitGroup == g).toList();
  }

  /// 删除账户。默认余额不为 0 或仍被账单引用时拒绝。
  /// [keepRecords] 为 true：账单保留（账户删除后记录仍在流水中）。
  /// [withRecords] 为 true：账户对应的账单先按正常删单逻辑删除，再删账户。
  /// 若账户属于多币种拆分组，则同组账户一起处理。
  String? deleteAccount(String id,
      {bool keepRecords = false, bool withRecords = false}) {
    final a = account(id);
    if (a == null) return '账户不存在';
    final group = splitGroupOf(id);
    final groupIds = {for (final acc in group) acc.id};
    // 先做全部校验（任何一个不通过就整组不删），避免先删账单才发现模板/计划
    // 仍在引用而中途退出，留下「账单已删、账户未删」的半成品状态。
    for (final acc in group) {
      final used = accountUsage(acc.id);
      if (!keepRecords && !withRecords && used.records > 0) {
        return '「${acc.name}」还有 ${used.records} 笔账单引用';
      }
      if (used.templates > 0) return '「${acc.name}」还有 ${used.templates} 个模板引用';
      if (used.plans > 0) return '「${acc.name}」还有 ${used.plans} 个存钱计划关联';
    }
    if (withRecords) {
      final ids = <String>{};
      for (final r in records) {
        if (groupIds.contains(r.accountId) ||
            (r.toAccountId != null && groupIds.contains(r.toAccountId))) {
          ids.add(r.id);
        }
      }
      final failed = <String>[];
      for (final rid in ids) {
        // deleteRecord 在封账账本会返回 false：不能忽略，否则账户已删而账单
        // 仍引用不存在的账户，形成孤儿记录。
        if (!deleteRecord(rid)) failed.add(rid);
      }
      if (failed.isNotEmpty) {
        return '有 ${failed.length} 笔账单位于已封账账本，未能删除，账户已保留';
      }
    }
    for (final acc in group) {
      (state.raw['accounts'] as List)
          .removeWhere((e) => e is Map && '${e['id']}' == acc.id);
    }
    // 账户删掉后，账单上指向它的「到账账户」引用必须一并清掉，
    // 否则延迟到账 / 报销登记时 accountId 会被写成已删 id，
    // _apply 找不到账户会静默跳过 → 钱没进任何账户、账单却显示已到账。
    // 移除字段（而非置空）才能让 `?? accountId` 回退到记账账户。
    for (final r in records) {
      if (groupIds.contains(r.settlementAccountId)) {
        r.raw.remove('settlementAccountId');
      }
      if (groupIds.contains('${r.raw['claimAccountId'] ?? ''}')) {
        r.raw.remove('claimAccountId');
      }
      if (groupIds.contains('${r.raw['aaReceivableId'] ?? ''}')) {
        r.raw.remove('aaReceivableId');
      }
    }
    // AA 分摊里指向被删账户的「收款账户」必须一并清掉：
    // 否则回款时把钱记进已删账户，_apply 找不到账户会静默跳过，
    // 表现为「回款成功但没有入账」。
    final aaList = state.raw['aaBills'];
    if (aaList is List) {
      for (final b in aaList) {
        if (b is Map &&
            groupIds.contains('${b['receivableAccountId'] ?? ''}')) {
          b.remove('receivableAccountId');
        }
      }
    }
    return null;
  }

  /// 流动资产（非信用、非应收应付、计入净资产）
  double liquidTotal() => state.accounts
      .where((a) =>
          !a.hidden &&
          a.type != 'credit' &&
          a.type != 'receivable' &&
          a.type != 'payable' &&
          a.includeInNet != false)
      .fold(0.0, (s, a) => s + accTotalBase(a));

  /// 信用卡实际欠款（溢缴不抵其他卡）
  double creditDebt() =>
      creditUtilizations().fold(0.0, (s, c) => s + (c.used > 0 ? c.used : 0));

  /// 还款记录：转账 + repayment 标记（对齐 Web creditRepayments）
  List<Record> creditRepayments([String? accountId]) {
    final list = records.where((r) {
      if (r.type != 'transfer') return false;
      // addRecord 会把 extra 内容平铺到顶层，历史/编辑器写入可能落在
      // 顶层或 raw['extra'] 内，两种都要认（P2 D1 修复）。
      final isRepay = r.raw['repayment'] == true ||
          r.extra['repayment'] == true ||
          r.raw['creditRepayments'] == true;
      if (!isRepay) return false;
      if (accountId == null) return true;
      final creditId = r.raw['creditAccountId'] ?? r.extra['creditAccountId'];
      return '$creditId' == accountId || r.raw['toAccountId'] == accountId;
    }).toList();
    list.sort((a, b) => a.date.compareTo(b.date) * -1);
    return list;
  }

  /// 自定义账户排序：把顺序写进每个账户的 `ord` 字段。
  /// 选择器等列表按 `ord` 升序优先，未设置的账户排在自定义顺序之后，
  /// 回退到原有的「类型 → 名称」规则。
  void reorderAccounts(List<String> orderedIds) {
    markRecordsChanged();
    var i = 0;
    final order = {for (final id in orderedIds) id: i++};
    for (final a in state.accounts) {
      final pos = order[a.id];
      if (pos == null) continue;
      a.raw['ord'] = pos;
    }
  }

  /// P2 C4：设置账户资产分项（'' / fixed / mortgage / auto / other）。
  void setAssetKind(String accountId, String kind) {
    final a = account(accountId);
    if (a == null) return;
    const allowed = {'', 'fixed', 'mortgage', 'auto', 'other'};
    a.raw['assetKind'] = allowed.contains(kind) ? kind : '';
  }

  /// P2 C4：按资产分项汇总（折本位币），返回 kind → 净值。
  /// 负债类账户按负数计入（房贷/车贷体现为负债）。
  Map<String, double> assetKindTotals({String? ledger}) {
    final out = <String, double>{
      'fixed': 0,
      'mortgage': 0,
      'auto': 0,
      'other': 0,
    };
    for (final a in state.accounts) {
      if (a.hidden || a.includeInNet == false || a.type == 'rc') continue;
      if (ledger != null && !accountInLedger(a, ledger)) continue;
      final kind = a.assetKind.isEmpty ? 'other' : a.assetKind;
      final v = accTotalBase(a);
      // 负债账户余额为负，直接累加即为负债额；非负债正常累加。
      out[kind] = round2((out[kind] ?? 0) + v);
    }
    return out;
  }

  /// P2 C5：新增一条资产估值历史记录（不覆盖已有记录）。
  /// value 为该时点估值，date 为 'YYYY-MM-DD'，note 可选。
  void addValuation(String accountId, num value, String date,
      {String note = ''}) {
    final a = account(accountId);
    if (a == null) return;
    final list =
        a.raw['valuations'] is List ? a.raw['valuations'] as List : <dynamic>[];
    a.raw['valuations'] = list;
    list.add(<String, dynamic>{
      'id': 'val${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'date': date,
      'value': round2(value),
      'note': note,
    });
    // 最新估值同步为该账户当前余额（保持资产页口径一致）
    a.raw['balance'] = round2(value);
  }

  /// P2 C5：某账户估值历史（按日期升序）。
  List<Map<String, dynamic>> valuationsOf(String accountId) {
    final a = account(accountId);
    if (a == null) return const [];
    final list = List<Map<String, dynamic>>.of(a.valuations);
    list.sort((x, y) => '${x['date']}'.compareTo('${y['date']}'));
    return list;
  }

  /// 账户排序比较键（供各列表统一使用）。
  /// 有 `ord` 的账户按其升序排在最前，其余按类型分组 + 名称。
  static int compareAccounts(Account a, Account b) {
    final oa = a.raw['ord'];
    final ob = b.raw['ord'];
    final hasA = oa is num;
    final hasB = ob is num;
    if (hasA && hasB) {
      final c = oa.toInt().compareTo(ob.toInt());
      if (c != 0) return c;
    } else if (hasA != hasB) {
      return hasA ? -1 : 1;
    }
    const groupOrder = {
      'fund': 0,
      'recharge': 0,
      'invest': 1,
      'investChart': 1,
      'safe': 1,
      'credit': 2,
      'huabei': 2,
    };
    final ga = groupOrder[a.type] ?? 3;
    final gb = groupOrder[b.type] ?? 3;
    if (ga != gb) return ga - gb;
    return a.name.compareTo(b.name);
  }
}
