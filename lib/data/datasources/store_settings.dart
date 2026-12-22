part of 'store.dart';

extension StoreSettings on Store {
  /// ---- P3：设置类写入 ----
  void setBudgetMonthly(num v) {
    setBudgetForMonth(monthKeyOf(DateTime.now()), v);
  }

  /// P2 C1：设置指定月份的预算，写入历史，不影响其他月份。
  /// 同时把 monthly 同步为当前月值（兼容旧 UI 直接读 monthly）。
  void setBudgetForMonth(String month, num v) {
    final b = state.budget;
    final value = v < 0 ? 0.0 : round2(v);
    final hist = b.raw['history'] is Map<String, dynamic>
        ? b.raw['history'] as Map<String, dynamic>
        : <String, dynamic>{};
    b.raw['history'] = hist;
    hist[month] = value;
    if (month == monthKeyOf(DateTime.now())) {
      b.raw['monthly'] = value;
    }
    b.raw['enabled'] = true;
  }

  /// P2 C1：查询某月预算。优先历史记录；旧数据无 history 时回退 monthly。
  num budgetForMonth(String month) {
    final b = state.budget;
    final hist = b.history;
    if (hist.containsKey(month)) return num.tryParse('${hist[month]}') ?? 0;
    // 当前月没有单独历史时，回退到 monthly（旧数据兼容）
    if (month == monthKeyOf(DateTime.now())) return b.monthly;
    return 0;
  }

  /// P2 C1：预算历史（月份 → 预算额），只读副本。
  Map<String, num> budgetHistory() => {
        for (final e in state.budget.history.entries)
          e.key: num.tryParse('${e.value}') ?? 0
      };

  /// P2 C2：预算结转开关。
  bool get budgetCarryOver => state.budget.carryOver;
  void setBudgetCarryOver(bool enabled) =>
      state.budget.raw['carryOver'] = enabled;

  /// P2 C2：某月结转金额（上月剩余，可为负=超支）。
  /// 开启结转时，从有预算的最早月份逐月推进到目标月的前一个月，
  /// 每月结转 = 上月(预算 + 结转 − 支出)；跨年由 DateTime 月份推进天然支持。
  /// 中间没有预算记录的月份按预算 0 参与，其支出仍会冲减结转（体现超支）。
  num budgetCarryIn(String month) {
    if (!budgetCarryOver) return 0;
    final history = budgetHistory();
    if (history.isEmpty) return 0;
    final months = history.keys.toList()..sort();
    final start = months.first;
    final startParts = start.split('-');
    if (startParts.length != 2) return 0;
    final parsedY = int.tryParse(startParts[0]);
    final parsedM = int.tryParse(startParts[1]);
    if (parsedY == null || parsedM == null) return 0;
    int y = parsedY;
    int m = parsedM;
    var carry = 0.0;
    var guard = 0;
    while (guard++ < 240) {
      final key =
          '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}';
      if (key.compareTo(month) >= 0) break;
      final budget = history[key] ?? 0;
      final spent = monthBudgetSpend(key);
      carry = round2(carry + budget - spent);
      // 推进一个月（跨年自动进位）
      m += 1;
      if (m > 12) {
        m = 1;
        y += 1;
      }
    }
    return carry;
  }

  /// P2 C2：某月可用预算 = 当月预算 + 结转金额（可能为负）。
  num budgetAvailable(String month) =>
      round2(budgetForMonth(month) + budgetCarryIn(month));

  void setCategoryBudget(String catId, num v) {
    final map = state.raw['categoryBudget'];
    final m = map is Map<String, dynamic> ? map : <String, dynamic>{};
    state.raw['categoryBudget'] = m;
    if (v > 0) {
      m[catId] = round2(v);
    } else {
      m.remove(catId);
    }
  }

  /// 手动汇率：1 code 折合多少基准币
  void setRate(String code, num v) {
    final s = state.settings.raw;
    final m = s['rates'] is Map<String, dynamic>
        ? s['rates'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['rates'] = m;
    m[code] = v;
  }

  /// 写入在线拉取到的自动汇率（1 code = ? 本位币）。
  /// 只写 autoRates 槽，不覆盖用户手设的 rates（rateOf 优先级：手动 > 自动 > 内置）。
  /// 返回实际写入的币种数。
  int applyOnlineRates(Map<String, double> rates, {String source = 'online'}) {
    final s = state.settings.raw;
    final auto = s['autoRates'] is Map<String, dynamic>
        ? Map<String, dynamic>.from(s['autoRates'] as Map)
        : <String, dynamic>{};
    final slot = auto['rates'] is Map
        ? Map<dynamic, dynamic>.from(auto['rates'] as Map)
        : <dynamic, dynamic>{};
    var n = 0;
    rates.forEach((k, v) {
      if (v > 0) {
        slot[k] = v;
        n++;
      }
    });
    auto['rates'] = slot;
    auto['source'] = source;
    auto['at'] = isoNow().substring(0, 16);
    s['autoRates'] = auto;
    return n;
  }

  void setProfileName(String v) {
    state.profile.raw['name'] = v.trim();
  }

  /// 本机锁屏凭据快照。备份包按设计会清空 pin/password/faceId，
  /// 恢复整包前先取一份，恢复后写回，避免「恢复一次锁就没了」。
  Map<String, dynamic> securitySnapshot() {
    final s = state.settings.raw;
    return <String, dynamic>{
      'pin': '${s['pin'] ?? ''}',
      'password': s['password'] == true,
      'faceId': s['faceId'] == true,
      'backupPass': '${s['backupPass'] ?? ''}',
    };
  }

  /// 把 [securitySnapshot] 的结果写回当前 settings。
  void applySecurity(Map<String, dynamic> snap) {
    if (snap.isEmpty) return;
    final s = state.settings.raw;
    s['pin'] = '${snap['pin'] ?? ''}';
    s['password'] = snap['password'] == true;
    s['faceId'] = snap['faceId'] == true;
    if (snap.containsKey('backupPass')) {
      s['backupPass'] = '${snap['backupPass'] ?? ''}';
    }
  }

  /// 备份加密密码（仅本机保存，导出/上传的备份包不含该字段）。
  String backupPassword() => '${state.settings.raw['backupPass'] ?? ''}'.trim();

  void setBackupPassword(String pass) {
    final v = pass.trim();
    if (v.isEmpty) {
      state.settings.raw.remove('backupPass');
    } else {
      state.settings.raw['backupPass'] = v;
    }
  }

  void setWebDav(Map<String, dynamic> patch) {
    final s = state.settings.raw;
    final w = s['webdav'] is Map<String, dynamic>
        ? s['webdav'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['webdav'] = w;
    w.addAll(patch);
  }

  Map<String, dynamic> webdavMap() {
    final s = state.settings.raw;
    final w = s['webdav'] is Map<String, dynamic>
        ? s['webdav'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['webdav'] = w;
    return w;
  }

  void setCloudBase(Map<String, dynamic> patch) {
    final s = state.settings.raw;
    final c = s['cloudbase'] is Map<String, dynamic>
        ? s['cloudbase'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['cloudbase'] = c;
    c.addAll(patch);
  }

  Map<String, dynamic> cloudbaseMap() {
    final s = state.settings.raw;
    final c = s['cloudbase'] is Map<String, dynamic>
        ? s['cloudbase'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['cloudbase'] = c;
    return c;
  }

  /// 财务扩展功能的外层入口显隐。未写入配置时默认显示，保证旧版本升级后
  /// 功能入口不丢失；关闭状态随 settings 一起进入本地快照与完整备份。
  bool financeFeatureEnabled(String id) {
    final s = state.settings.raw;
    final visibility = s['financeFeatureVisibility'];
    if (visibility is Map && visibility.containsKey(id)) {
      return visibility[id] == true;
    }
    return true;
  }

  void setFinanceFeatureEnabled(String id, bool enabled) {
    final s = state.settings.raw;
    final raw = s['financeFeatureVisibility'];
    final visibility = raw is Map<String, dynamic>
        ? raw
        : <String, dynamic>{};
    if (enabled) {
      visibility.remove(id);
    } else {
      visibility[id] = false;
    }
    if (visibility.isEmpty) {
      s.remove('financeFeatureVisibility');
    } else {
      s['financeFeatureVisibility'] = visibility;
    }
  }

  /// 界面显示名 = 本地昵称，与登录账号(username)相互独立。
  /// 登录账号仅用于身份/同步，昵称是用户可随时修改的展示名（首页、我的、账号中心大卡）。
  String accountDisplayName() {
    final n = state.profile.name.trim();
    return n.isEmpty ? '有数用户' : n;
  }

  /// 登录账号名（username），仅用于展示/同步，不作为昵称显示。
  String cloudUsername() {
    final cb = cloudbaseMap();
    return '${cb['username'] ?? ''}'.trim();
  }

  // ---- 微信号（暂时手输，提交后不可修改）----
  // 微信一键 OAuth 登录相关代码已暂时停用（见本文件下方注释与 wechat_auth.dart），
  // 当前改为用户手输自己的微信号，随整包备份同步。

  Map<String, dynamic> wechatMap() {
    final s = state.settings.raw;
    final w = s['wechat'] is Map<String, dynamic>
        ? s['wechat'] as Map<String, dynamic>
        : <String, dynamic>{};
    s['wechat'] = w;
    return w;
  }

  /// 已填写的微信号（手输），空表示未填写。
  String wechatId() => '${wechatMap()['id'] ?? ''}'.trim();

  bool get wechatBound => wechatId().isNotEmpty;

  /// 写入微信号。仅在首次（当前为空）时生效，提交后不可修改。
  void setWechatId(String value) {
    final v = value.trim();
    if (v.isEmpty || wechatId().isNotEmpty) return;
    wechatMap()['id'] = v;
  }

  // 微信 OAuth 一键登录已停用（旧实现见 git 历史），当前改为手输微信号。

  // ---- 在线热更新：只更新预设，不覆盖用户数据 ----

  /// 当前已应用的远程配置版本号（0 表示从未应用过）
  int get remoteConfigVersion {
    final v = state.settings.raw['remoteConfigVersion'];
    return v is num ? v.round() : 0;
  }

  String get remoteConfigNotice =>
      '${state.settings.raw['remoteConfigNotice'] ?? ''}';

  String get remoteConfigAt => '${state.settings.raw['remoteConfigAt'] ?? ''}';

  /// 应用远程配置，返回本机是否真正改动（版本更大或 force）。
  /// 安全边界：
  ///  - 汇率只写 settings.autoRates.rates（自动槽），用户手设的 settings.rates 不覆盖；
  ///  - 分类仅按 id 去重追加预设，用户已有的同名/同 id 与自建分类一律不动、不删除。
  ///  - 不触碰账单 / 账户 / 预算 / 模板 / 任何用户产生的数据。
  bool applyRemoteConfig(dynamic config, {bool force = false}) {
    // 兼容直接传 RemoteConfigData（通过 getter 取值）或 Map（便于测试）
    final int version;
    final String notice;
    final Map rates;
    final List categories;
    final dynamic j = config;
    if (j is Map) {
      version = (j['version'] is num) ? (j['version'] as num).round() : 0;
      notice = '${j['notice'] ?? ''}';
      rates =
          j['rates'] is Map ? j['rates'] as Map : const <dynamic, dynamic>{};
      categories =
          j['categories'] is List ? j['categories'] as List : const <dynamic>[];
    } else {
      // RemoteConfigData：用运行时 getter 读取，避免引入类型依赖导致的循环引用
      version = (j.version is num) ? (j.version as num).round() : 0;
      notice = j.notice;
      rates = j.rates;
      categories = j.categories;
    }
    if (version <= 0) return false;
    final s = state.settings.raw;
    final local = s['remoteConfigVersion'];
    final localVer = local is num ? local.round() : 0;
    if (!force && version <= localVer) return false;

    var changed = false;

    // 1) 汇率 → 自动汇率槽（手动 rates 优先级更高，不受影响）
    if (rates.isNotEmpty) {
      final auto = s['autoRates'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(s['autoRates'] as Map)
          : <String, dynamic>{};
      final autoRates = auto['rates'] is Map
          ? Map<dynamic, dynamic>.from(auto['rates'] as Map)
          : <dynamic, dynamic>{};
      rates.forEach((k, v) {
        if (v is num && v > 0) autoRates['$k'] = v.toDouble();
      });
      auto['rates'] = autoRates;
      auto['source'] = 'remote';
      s['autoRates'] = auto;
      changed = true;
    }

    // 2) 分类 → 按 id 去重追加，不动用户已有分类
    final cats = state.raw['categories'];
    final list = cats is List ? cats : (state.raw['categories'] = <dynamic>[]);
    final ids = <String>{};
    for (final c in list) {
      if (c is Map) ids.add('${c['id']}');
    }
    for (final item in categories) {
      if (item is! Map) continue;
      final id = '${item['id'] ?? ''}';
      if (id.isEmpty || ids.contains(id)) continue;
      final cname = '${item['name'] ?? ''}';
      // 复制一份写入，保留 id/name/icon/type/color/parentId 白名单字段；
      // 远端没带图标时用新线性图标兜底。
      final fallbackIcon = categoryLinearIconFor(cname);
      list.add(<String, dynamic>{
        'id': id,
        'name': cname,
        'icon':
            '${item['icon'] ?? (fallbackIcon.isEmpty ? categoryLinearIconFor('其他') : fallbackIcon)}',
        'type': '${item['type'] ?? 'expense'}',
        'color': '${item['color'] ?? '#7C8DB5'}',
        'parentId': item['parentId'],
      });
      ids.add(id);
      changed = true;
    }

    // 3) 记录版本 / 说明 / 时间（即使内容无变化，也要推进版本避免反复拉取）
    s['remoteConfigVersion'] = version;
    if (notice.isNotEmpty) s['remoteConfigNotice'] = notice;
    s['remoteConfigAt'] = DateTime.now().toIso8601String();
    return changed || version != localVer;
  }

  /// 稳定的设备 ID：首次生成后写入配置，卸载重装才会变。
  /// 作为 CloudBase 登录的 x-device-id，保证同一 App 实例始终是同一设备。
  String cloudbaseDeviceId() {
    final c = cloudbaseMap();
    var id = '${c['deviceId'] ?? ''}';
    if (id.isEmpty) {
      final n = DateTime.now().microsecondsSinceEpoch;
      id = 'icost-${n.toRadixString(36)}-${(n % 100000).toRadixString(36)}';
      c['deviceId'] = id;
    }
    return id;
  }

  // ---- P2 F3：自动标签规则 ----

  /// 自动标签规则列表：每条为 {id, keywords, tagId, enabled}。
  /// keywords 为逗号分隔的关键词，记账时备注命中任意关键词即自动打上 tagId。
  List<Map<String, dynamic>> autoTagRules() {
    final v = state.settings.raw['autoTagRules'];
    if (v is! List) return const [];
    return [for (final e in v) e is Map<String, dynamic> ? e : _mapF3(e)];
  }

  Map<String, dynamic> _mapF3(Map e) => e.map((k, v) => MapEntry('$k', v));

  /// 添加/替换一条自动标签规则
  void setAutoTagRule(Map<String, dynamic> rule) {
    final list = <Map<String, dynamic>>[
      for (final e in autoTagRules()) Map<String, dynamic>.from(e)
    ];
    final id = '${rule['id'] ?? ''}';
    final idx = list.indexWhere((e) => '${e['id']}' == id);
    if (idx >= 0) {
      list[idx] = Map<String, dynamic>.from(rule);
    } else {
      list.add(<String, dynamic>{
        'id': id.isEmpty
            ? 'atr${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
            : id,
        ...rule,
      });
    }
    state.settings.raw['autoTagRules'] = list;
  }

  void removeAutoTagRule(String id) {
    final list = autoTagRules().where((e) => '${e['id']}' != id).toList();
    state.settings.raw['autoTagRules'] = list;
  }

  /// 按备注匹配自动标签规则，返回应自动打上的标签 id 集合。
  Set<String> matchAutoTags(String note) {
    final out = <String>{};
    if (note.trim().isEmpty) return out;
    final lower = note.toLowerCase();
    for (final rule in autoTagRules()) {
      if (rule['enabled'] == false) continue;
      final tagId = '${rule['tagId'] ?? ''}';
      if (tagId.isEmpty) continue;
      final kws = '${rule['keywords'] ?? ''}'
          .split(RegExp(r'[,，;；]'))
          .map((s) => s.trim().toLowerCase())
          .where((s) => s.isNotEmpty);
      if (kws.any(lower.contains)) out.add(tagId);
    }
    return out;
  }

  // ---- 财务健康（对齐 Web healthScore） ----
}
