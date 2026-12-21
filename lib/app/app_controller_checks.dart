part of 'app_controller.dart';

extension AppControllerChecks on AppController {
  /// 免登录更新检查（供「检查更新」页与每日检测共用）。
  /// localCode / localConfigVersion 可注入；本机版本默认从原生通道读取。
  Future<UpdateCheckResult> checkForUpdates({
    CheckUpdateService? service,
    int? localCode,
    int? localConfigVersion,
  }) async {
    final store = _store;
    if (store == null) {
      return UpdateCheckResult.fail('数据尚未就绪');
    }
    final svc = service ?? CheckUpdateService();
    try {
      int code = localCode ?? 0;
      if (localCode == null) {
        final v = await AppInstaller.appVersion();
        code = (v?['code'] as num?)?.toInt() ?? 0;
      }
      return await svc.check(
        localCode: code,
        localConfigVersion: localConfigVersion ?? store.remoteConfigVersion,
      );
    } catch (e) {
      return UpdateCheckResult.fail('检查更新失败：$e');
    } finally {
      if (service == null) svc.close();
    }
  }

  /// 每天首次打开检测一次更新（免登录）。有 App 新版本时发出提醒信号。
  /// 任何失败都静默吞掉，不影响启动。可注入 service / 日期 / 本机版本便于测试。
  Future<void> checkUpdateOncePerDay({
    CheckUpdateService? service,
    int? localCode,
    String? today,
  }) async {
    final store = _store;
    if (store == null) return;
    // 用户在设置里关掉自动检查（或云端通道关闭且未手动开启）时，启动不打扰
    if (!autoCheckUpdateEnabled) return;
    final day = today ?? AppController.updateCheckDay();
    final s = store.state.settings.raw;
    if (s['lastUpdateCheckDate'] == day) return;
    // 先标记再检查，避免网络失败时反复重试；失败也按「今天已检查」处理。
    s['lastUpdateCheckDate'] = day;
    commit();
    try {
      final r = await checkForUpdates(service: service, localCode: localCode);
      if (!r.ok || !r.appUpdate || r.release == null) return;
      final rel = r.release!;
      // 点过「稍后」的同版本不再弹；强制更新必须提示
      if (!rel.required && skippedUpdateCode == rel.versionCode) return;
      updatePromptTick.value = rel;
    } catch (_) {
      // 静默：每日检测不应打扰用户
    }
  }

  /// 每日预算提醒：每天首次打开时检查本月支出，达到阈值推送一条本地通知。
  /// 阈值：100% 已超支、80% 接近上限。同一天只提醒一次，等级升级时可再次提醒。
  /// 任何失败静默吞掉，不影响启动。可注入 today / store 便于测试。
  Future<void> checkBudgetAlertOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final st = store.state;
    // 预算开关或提醒开关关闭时不打扰
    if (!st.budget.enabled || st.settings.raw['remind'] != true) return;

    final day = today ?? AppController.updateCheckDay();
    final s = st.settings.raw;
    final last = '${s['lastBudgetAlertDay'] ?? ''}';
    final lastLevel = '${s['lastBudgetAlertLevel'] ?? ''}';
    final monthly = st.budget.monthly.toDouble();
    if (monthly <= 0) return;

    // 本月支出（预算口径）：与账单页 / 预算管理页共用 store 的统一口径
    final month = day.substring(0, 7);
    final spent = store.monthBudgetSpend(month);
    final pct = spent / monthly;
    // 提醒阈值可配（settings.budgetAlertPct，50-100，默认 80）
    final alertPctRaw = num.tryParse('${s['budgetAlertPct'] ?? 80}') ?? 80;
    final alertPct =
        (alertPctRaw < 50 || alertPctRaw > 100 ? 80 : alertPctRaw.toInt()) /
            100;
    final level = pct >= 1 ? 'over' : (pct >= alertPct ? 'warn' : 'ok');
    if (level == 'ok') return;
    // 同一天、同等级不重复提醒；从 warn 升级到 over 仍提醒
    if (last == day && lastLevel == level) return;

    s['lastBudgetAlertDay'] = day;
    s['lastBudgetAlertLevel'] = level;
    commit();

    final symbol = store.baseCurrency() == 'CNY' ? '¥' : store.baseCurrency();
    final title = level == 'over' ? '⚠️ 本月预算已超支' : '本月预算接近上限';
    final body = level == 'over'
        ? '已花 $symbol${spent.toStringAsFixed(0)}，超出预算 $symbol${(spent - monthly).toStringAsFixed(0)}。'
        : '已用 ${(pct * 100).toStringAsFixed(0)}%，剩余 $symbol${(monthly - spent).toStringAsFixed(0)}。';
    try {
      await Notifier.showBudgetAlert(level: level, title: title, body: body);
    } catch (_) {
      // 静默：通知失败不应影响启动
    }
  }

  /// 每日消费异常预警：每天首次打开时，检测本月各分类支出是否明显高于
  /// 历史月均（默认超出 50%），命中则推送一条本地通知。同一天只提醒一次。
  /// 阈值可通过设置里的 spikeAlert.pct 调整；关闭时不打扰。任何失败静默吞掉。
  Future<void> checkSpikeAlertOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final s = store.state.settings.raw;
    final cfg = s['spikeAlert'];
    if (cfg is! Map) return; // 未配置 = 未开启
    if (cfg['enabled'] != true) return;

    final day = today ?? AppController.updateCheckDay();
    if ('${s['lastSpikeAlertDay'] ?? ''}' == day) return; // 今天已提醒

    final threshold =
        (cfg['pct'] is num) ? (cfg['pct'] as num).toDouble() / 100.0 : 0.5;
    final month = day.length >= 7 ? day.substring(0, 7) : day;
    final alerts =
        SpikeDetector.detect(store, month: month, threshold: threshold);
    if (alerts.isEmpty) return;

    s['lastSpikeAlertDay'] = day;
    commit();

    final top = alerts.first;
    final symbol = store.baseCurrency() == 'CNY' ? '¥' : store.baseCurrency();
    final title = '⚠️ ${top.catName}消费异常偏高';
    final extra = alerts.length > 1 ? '，另有 ${alerts.length - 1} 类也偏高' : '';
    final body = '本月已花 $symbol${top.current.toStringAsFixed(0)}，'
        '是平时月均（$symbol${top.average.toStringAsFixed(0)}）的'
        '${(top.ratio * 100).toStringAsFixed(0)}%$extra。';
    try {
      await Notifier.showSpikeAlert(title: title, body: body);
    } catch (_) {
      // 静默
    }
  }

  /// 每日券包到期提醒：每天首次打开时，检查已过期或 7 天内到期且未用完的券包，
  /// 汇总推送一条本地通知。同一天只提醒一次；可在设置 benefitExpiryRemind=false 关闭。
  Future<void> checkBenefitExpiryOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final s = store.state.settings.raw;
    if (s['benefitExpiryRemind'] == false) return;
    final day = today ?? AppController.updateCheckDay();
    if ('${s['lastBenefitExpiryAlertDay'] ?? ''}' == day) return;
    final dayDate = DateTime.tryParse(day) ?? DateTime.now();
    final list = store.benefitExpiryReminders(today: dayDate);
    if (list.isEmpty) return;

    s['lastBenefitExpiryAlertDay'] = day;
    commit();

    var expired = 0;
    for (final p in list) {
      if (store.benefitExpiryState(p, today: dayDate) == 'expired') expired++;
    }
    final soon = list.length - expired;
    final names = list.take(3).map((p) => p.name).join('、');
    final parts = <String>[];
    if (expired > 0) parts.add('已过期 $expired 个');
    if (soon > 0) parts.add('即将到期 $soon 个');
    final title = expired > 0 ? '有券包已过期' : '有券包即将到期';
    final body = '${parts.join('，')}：$names${list.length > 3 ? ' 等' : ''}。'
        '请尽快使用，避免券过期浪费。';
    try {
      await Notifier.showBenefitExpiryAlert(title: title, body: body);
    } catch (_) {
      // 静默：通知失败不应影响启动
    }
  }

  /// 每日待办提醒：每天首次打开时，检查当天到期或已逾期且开启提醒的未完成待办，
  /// 汇总推送一条本地通知。同一天只提醒一次；关闭提醒的待办跳过。失败静默吞掉。
  Future<void> checkTodoReminderOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final day = today ?? AppController.updateCheckDay();
    final s = store.state.settings.raw;
    if ('${s['lastTodoAlertDay'] ?? ''}' == day) return; // 今天已提醒

    final due = <TodoItem>[];
    final overdue = <TodoItem>[];
    for (final t in store.todos) {
      if (!t.remind || t.done || t.due.isEmpty) continue;
      final st = TodoStatus.of(t, today: day);
      if (st == TodoStatus.due) {
        due.add(t);
      } else if (st == TodoStatus.overdue) {
        overdue.add(t);
      }
    }
    if (due.isEmpty && overdue.isEmpty) return;

    s['lastTodoAlertDay'] = day;
    commit();

    final parts = <String>[];
    if (due.isNotEmpty) {
      parts.add('今天到期：${due.take(3).map((t) => t.title).join('、')}'
          '${due.length > 3 ? ' 等 ${due.length} 项' : ''}');
    }
    if (overdue.isNotEmpty) {
      parts.add('已逾期 ${overdue.length} 项：'
          '${overdue.take(2).map((t) => t.title).join('、')}'
          '${overdue.length > 2 ? ' 等' : ''}');
    }
    final title = due.isNotEmpty ? '有待办今天到期' : '有待办已逾期';
    try {
      await Notifier.showTodoReminder(title: title, body: parts.join('\n'));
    } catch (_) {
      // 静默：通知失败不应影响启动
    }
  }

  /// P2 D2：启动时把信用卡最近各期账单快照落到账户上（只补缺 / 刷新最新期）。
  Future<void> captureCreditBillSnapshotsOnOpen() async {
    final store = _store;
    if (store == null) return;
    try {
      final n = store.captureCreditBillSnapshots();
      if (n > 0) commit();
    } catch (_) {
      // 快照失败不影响启动
    }
  }

  /// P2 D3：信用卡还款提醒。每天首次打开时检查，还款日当天或前一天推送
  /// 一条汇总通知；关闭设置 creditRepayRemind=false 后不再提醒。
  Future<void> checkCreditRepayReminderOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final s = store.state.settings.raw;
    if (s['creditRepayRemind'] == false) return;
    final day = today ?? AppController.updateCheckDay();
    if ('${s['lastCreditRepayAlertDay'] ?? ''}' == day) return;
    final todayDate = DateTime.tryParse(day);
    if (todayDate == null) return;
    final n0 = DateTime(todayDate.year, todayDate.month, todayDate.day);

    final dueItems = <({String name, String amount, String when})>[];
    for (final a in store.state.accounts) {
      if (a.hidden || a.type != 'credit') continue;
      final dueDay = a.dueDay.toInt();
      if (dueDay < 1 || dueDay > 31) continue;
      DateTime dayIn(int y, int m) {
        final last = DateTime(y, m + 1, 0).day;
        return DateTime(y, m, dueDay > last ? last : dueDay);
      }

      var due = dayIn(n0.year, n0.month);
      if (due.isBefore(n0)) due = dayIn(n0.year, n0.month + 1);
      final diff = due.difference(n0).inDays;
      if (diff != 0 && diff != 1) continue;
      final st = store.creditStatement(a, now: n0);
      final debt = st?.amount ?? 0;
      final totalDebt = st?.totalDebt ?? -store.accTotalBase(a);
      if (totalDebt <= 0.005) continue;
      final cur = st?.currency ?? store.accMain(a);
      final amount = debt > 0.005 ? debt : totalDebt;
      dueItems.add((
        name: a.name,
        amount: '$cur ${amount.toStringAsFixed(2)}',
        when: diff == 0 ? '今天' : '明天',
      ));
    }
    if (dueItems.isEmpty) return;

    s['lastCreditRepayAlertDay'] = day;
    commit();

    final todayItems = dueItems.where((e) => e.when == '今天').toList();
    final tomorrowItems = dueItems.where((e) => e.when == '明天').toList();
    final parts = <String>[];
    if (todayItems.isNotEmpty) {
      parts.add('今天到期：${todayItems.take(3).map((e) => '${e.name} ${e.amount}').join('、')}');
    }
    if (tomorrowItems.isNotEmpty) {
      parts.add('明天到期：${tomorrowItems.take(3).map((e) => '${e.name} ${e.amount}').join('、')}');
    }
    final title = todayItems.isNotEmpty ? '有信用卡今天到期' : '信用卡明天还款';
    try {
      await Notifier.showCreditRepayReminder(
          title: title, body: parts.join('\n'));
    } catch (_) {
      // 静默：通知失败不应影响启动
    }
  }

  /// P2 D5：分期每期到期提醒。每天首次打开时检查次日 / 当日到期或已逾期的
  /// 待还期次，汇总推送一条通知；关闭 installmentRemind=false 后不再提醒。
  Future<void> checkInstallmentReminderOncePerDay({String? today}) async {
    final store = _store;
    if (store == null) return;
    final s = store.state.settings.raw;
    if (s['installmentRemind'] == false) return;
    final day = today ?? AppController.updateCheckDay();
    if ('${s['lastInstallmentAlertDay'] ?? ''}' == day) return;
    final todayDate = DateTime.tryParse(day);
    if (todayDate == null) return;
    final n0 = DateTime(todayDate.year, todayDate.month, todayDate.day);

    final items = <({String name, int seq, String amount, String when})>[];
    for (final p in store.state.periodic) {
      if (p['archived'] == true) continue;
      final pName = '${p['name'] ?? '分期'}';
      final cur = '${p['currency'] ?? store.baseCurrency()}';
      List<Map<String, dynamic>> insts;
      try {
        insts = store.ensureInstallments(p);
      } catch (_) {
        continue;
      }
      for (final inst in insts) {
        final status = '${inst['status'] ?? 'pending'}';
        if (status == 'paid' || status == 'skipped') continue;
        final due = DateTime.tryParse('${inst['dueDate'] ?? ''}');
        if (due == null) continue;
        final d0 = DateTime(due.year, due.month, due.day);
        final diff = d0.difference(n0).inDays;
        if (diff > 1) continue;
        final seq = int.tryParse('${inst['seq'] ?? 0}') ?? 0;
        final amt = num.tryParse('${inst['amount'] ?? 0}') ?? 0;
        items.add((
          name: pName,
          seq: seq,
          amount: '$cur ${amt.toStringAsFixed(2)}',
          when: diff == 0 ? '今天' : (diff == 1 ? '明天' : '已逾期'),
        ));
      }
    }
    if (items.isEmpty) return;

    s['lastInstallmentAlertDay'] = day;
    commit();

    final soon = items.where((e) => e.when != '已逾期').toList();
    final overdue = items.where((e) => e.when == '已逾期').toList();
    final parts = <String>[];
    if (soon.isNotEmpty) {
      parts.add(soon
          .take(3)
          .map((e) => '${e.name} 第${e.seq}期 \$${e.amount}（${e.when}到期）')
          .join('\n'));
    }
    if (overdue.isNotEmpty) {
      parts.add('已逾期 ${overdue.length} 期：'
          '${overdue.take(2).map((e) => '${e.name} 第${e.seq}期').join('、')}');
    }
    final title = soon.isNotEmpty ? '分期还款提醒' : '有分期已逾期';
    try {
      await Notifier.showInstallmentReminder(
          title: title, body: parts.join('\n'));
    } catch (_) {
      // 静默：通知失败不应影响启动
    }
  }
}
