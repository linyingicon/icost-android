/// 数据层采用「JSON 为准、模型为视图」的结构：
/// 每张账单 / 账户 / 分类都保留完整原始 Map，字段通过 getter 读取，
/// 写回时先拷贝原始 Map 再改动，因此 Web 端多出来的字段、缺失的字段都不会在迁移中丢失。
library;

import 'package:youshu_app/core/utils/safe_json.dart' as safe;

/// 数值读取统一入口：实现收敛到 `core/utils/safe_json.dart`。
/// 非法字符串（含 'NaN' / 'Infinity'，tryParse 会返回 double.nan/infinity）
/// 一律当作 0，避免脏数据污染金额计算并导致 UI 崩溃。
num _num(dynamic v) => safe.jsonNum(v);
bool _bool(dynamic v) => safe.jsonBool(v);
String _str(dynamic v, [String fallback = '']) => safe.jsonString(v, fallback);
List<String> _strs(dynamic v) => safe.jsonStringList(v);
Map<String, dynamic> _map(dynamic v) => safe.jsonMap(v);

/// 账单。金额沿用「元」为单位，与 Web 端 JSON 完全一致。
class Record {
  final Map<String, dynamic> raw;
  Record(this.raw);

  factory Record.fromJson(Map<String, dynamic> j) =>
      Record(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get type => _str(raw['type'], 'expense');
  num get amount => _num(raw['amount']);
  String get currency => _str(raw['currency'], 'CNY');
  String get catId => _str(raw['catId']);
  String get accountId => _str(raw['accountId']);
  String? get toAccountId =>
      raw['toAccountId'] == null ? null : _str(raw['toAccountId']);
  String get note => _str(raw['note']);
  String get date => _str(raw['date']);
  String get ledger => _str(raw['ledger']);
  String? get photo => raw['photo'] == null ? null : _str(raw['photo']);
  num get fee => _num(raw['fee']);
  num get discount => _num(raw['discount']);

  /// 香港储蓄卡消费自动计算的预计返现（不改余额，待银行结算）
  num get cashbackAmount => _num(raw['cashbackAmount']);
  double get cashbackRate =>
      raw['cashbackRate'] is num ? (raw['cashbackRate'] as num).toDouble() : 0;
  String get cashbackBank => _str(raw['cashbackBank']);

  /// 汇丰信用卡消费折算的 Reward+ 积分（分）：精确值，可含小数
  num get rcPoints => _num(raw['rcPoints']);

  /// 本笔最多能入账的整数积分：一律由 [rcPoints] 向下取整推导。
  /// 不再返回缓存的 rcPostPoints 字段——旧版本曾把 215.6 之类的小数分缓存
  /// 进去，直接信任会让界面长期显示过期的「可入账」值。
  num get rcPostPoints {
    final v = rcPoints.toDouble();
    return v <= 0 ? 0 : (v + 1e-9).floorToDouble();
  }

  /// 本笔结转给下一笔的小数零头（分）
  num get rcFracOut => _num(raw['rcFracOut']);

  /// 本笔从上一笔继承的小数零头（分）
  num get rcFracIn => _num(raw['rcFracIn']);
  String get rcPostDate => _str(raw['rcPostDate']);
  String get rcStatus => _str(raw['rcStatus']);

  /// 向下取整后未计入基础积分的签账零头（港币等值）
  num get rcRemainder => _num(raw['rcRemainder']);

  /// 本笔继承的上一笔零头（港币等值）：凑整时并入本笔一起算分
  num get rcCarryIn => _num(raw['rcCarryIn']);

  /// 因继承了上一笔零头而多凑出的基础积分（分）
  num get rcCarryBonus => _num(raw['rcCarryBonus']);

  /// 积分入账的 RC 子账户币种：CNY / HKD
  String get rcSubCurrency => _str(raw['rcSubCurrency'], 'HKD');

  /// 支付渠道：applepay / unionpay_qr / wechat_alipay / card
  String get channel => _str(raw['channel']);

  /// 本笔适用的积分档位（百分比）：0.4 / 2.4 / 4.4
  num get rcRate => _num(raw['rcRate']);
  List<String> get tagIds => _strs(raw['tagIds']);
  bool get excludeFromStats => _bool(raw['excludeFromStats']);
  bool get excludeFromBudget => _bool(raw['excludeFromBudget']);
  String? get toCurrency =>
      raw['toCurrency'] == null ? null : _str(raw['toCurrency']);
  num? get toAmount => raw['toAmount'] == null ? null : _num(raw['toAmount']);
  bool get toCurOverride => _bool(raw['toCurOverride']);
  bool get toAmountManual => _bool(raw['toAmountManual']);

  /// 转账在途：已从转出账户扣款，尚未计入转入账户
  bool get pendingTransfer => _bool(raw['pendingTransfer']);
  String get transferExpectedAt => _str(raw['transferExpectedAt']);

  /// 收支延迟到账：记账时不动账户余额，到账登记后才扣/加
  bool get pendingSettlement => _bool(raw['pendingSettlement']);
  String get settlementExpectedAt => _str(raw['settlementExpectedAt']);
  String get settlementAccountId => _str(raw['settlementAccountId']);

  /// 已到账金额（转入币种）/ 已报销金额 / 已退款金额 / 已入账积分
  num get transferArrivedAmount => _num(raw['transferArrivedAmount']);

  /// RC 积分到账明细流水：[{'at': ISO时间, 'points': 分数}, ...]
  List<Map<String, dynamic>> get rcPostLogs {
    final v = raw['rcPostLogs'];
    if (v is! List) return const [];
    return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  num get claimArrivedAmount => _num(raw['claimArrivedAmount']);
  num get refundArrivedAmount => _num(raw['refundArrivedAmount']);
  num get rcArrivedPoints => _num(raw['rcArrivedPoints']);
  bool get feeIncluded => _bool(raw['feeIncluded']);

  /// 优惠拆出的从属账单：金额仍记在支出侧，但统计时抵减支出、余额加回
  bool get isDiscount => _bool(raw['isDiscount']);

  /// 从属账单指向的主账单 ID（优惠 / 手续费）
  String? get companionOf =>
      raw['companionOf'] == null ? null : _str(raw['companionOf']);
  bool get refunded => _bool(raw['refunded']);
  String? get refundStatus =>
      raw['refundStatus'] == null ? null : _str(raw['refundStatus']);
  String? get claimStatus =>
      raw['claimStatus'] == null ? null : _str(raw['claimStatus']);
  String? get linkId => raw['linkId'] == null ? null : _str(raw['linkId']);

  /// 到账批次明细（四类待到账共用）：[{'amount': 金额, 'accountId': 到账卡ID, 'date': ISO时间}, ...]
  /// 每登记一笔到账追加一条，支持一笔款分批进不同卡；撤销到账时清空。
  List<Map<String, dynamic>> get arrivalBatches {
    final v = raw['arrivalBatches'];
    if (v is! List) return const [];
    return v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  Map<String, dynamic> get extra => _map(raw['extra']);

  /// 权益转卖流水的关联字段（addRecord 把 extra 平铺到 record 顶层）
  String get benefitPkgId => _str(raw['benefitPkgId']);
  String get benefitSaleId => _str(raw['benefitSaleId']);
  String get benefitRole => _str(raw['benefitRole']);
  String get benefitLabel => _str(raw['benefitLabel']);

  /// 权益流水：关联券包用 benefitPkgId，独立转卖没有券包但有 benefitSaleId。
  bool get isBenefitFlow =>
      benefitRole.isNotEmpty &&
      (benefitPkgId.isNotEmpty ||
          benefitSaleId.isNotEmpty ||
          benefitLabel.isNotEmpty);
  String get monthKey => date.length >= 7 ? date.substring(0, 7) : date;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class CurrencySub {
  final Map<String, dynamic> raw;
  CurrencySub(this.raw);

  String get code => _str(raw['code']);
  num get balance => _num(raw['balance']);
  set balance(num v) => raw['balance'] = v;

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Account {
  final Map<String, dynamic> raw;
  Account(this.raw);

  factory Account.fromJson(Map<String, dynamic> j) =>
      Account(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get name => _str(raw['name']);

  /// 已去除空格等分隔符的完整卡号；仅用于存储、表单回填和后四位计算。
  String get cardNo => _str(raw['cardNo']).replaceAll(RegExp(r'\s+'), '');

  /// 银行卡号后四位。非银行卡或卡号不足四位时返回 null。
  String? get cardLast4 {
    if (type != 'fund' && type != 'credit') return null;
    final digits = cardNo.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return null;
    return digits.substring(digits.length - 4);
  }

  /// 列表、选择器等表面位置使用的账户名：银行卡追加尾号，便于区分同行多卡。
  /// 若用户已在名称中写过该尾号，则不重复追加。
  String get displayName {
    final last4 = cardLast4;
    if (last4 == null || name.contains(last4)) return name;
    return '$name（$last4）';
  }

  /// 尾号后缀「（1234）」：无尾号或名称已含尾号时为空串。
  /// 供需要单独排版尾号的界面使用（长名称被压缩时尾号不被省略）。
  String get cardSuffix {
    final last4 = cardLast4;
    if (last4 == null || name.contains(last4)) return '';
    return '（$last4）';
  }

  /// 展示名主体（不含尾号后缀），配合 [cardSuffix] 使用。
  String get displayNameBase => name;

  /// 记账页横向账户 chip 使用的短名称：限制主体长度，但保留尾号。
  String get chipDisplayName {
    final last4 = cardLast4;
    if (last4 == null) {
      return name.length > 5 ? '${name.substring(0, 5)}…' : name;
    }
    if (name.contains(last4)) {
      return name.length > 10 ? '${name.substring(0, 10)}…' : name;
    }
    final base = name.length > 6 ? '${name.substring(0, 6)}…' : name;
    return '$base $last4';
  }

  String get type => _str(raw['type'], 'fund');
  String get icon => _str(raw['icon']);
  bool get archived => raw['archived'] == true;
  bool get hidden => _bool(raw['hidden']) || archived;

  /// 记账时可被选择：默认 true；关闭后账户仍显示在资产页，只是记账选不到
  bool get selectable =>
      !archived &&
      (raw.containsKey('selectable') ? _bool(raw['selectable']) : true);

  /// 归属账本：空表示全部账本；非空时账户只在该账本显示/可选
  String get ledgerOf => _str(raw['ledger']);

  /// 出账日账单计入当期：信用卡账单日当天的消费计入本期（默认关）
  bool get billInPeriod => raw['billInPeriod'] == true;
  bool? get includeInNet =>
      raw.containsKey('includeInNet') ? _bool(raw['includeInNet']) : null;

  /// 账户主币种：以 subs 第一行为准（与 accMain / 余额展示口径一致），
  /// 老数据或单币种账户没有 subs 时回落到 currency 字段。
  /// 避免 currency 与 subs 不一致时「选了美元却显示 ¥」。
  String get currency {
    final v = raw['subs'];
    if (v is List && v.isNotEmpty) {
      final first = v.first;
      if (first is Map) {
        final c = _str(first['code']);
        if (c.isNotEmpty) return c;
      }
    }
    return _str(raw['currency'], 'CNY');
  }

  num get balance => _num(raw['balance']);

  /// 冻结押金：八达通 / 内地交通卡等办卡押金，退卡时才退、不能当现金花。
  /// 按账户主币种存一个数值；计入总资产（可退），但不计入可消费余额。
  num get deposit => _num(raw['deposit']);
  String get limitGroup => _str(raw['limitGroup']);

  /// 多币种拆分组标识：同一次拆分产生的账户共享此 id，删除时同组一起删
  String get splitGroup => _str(raw['splitGroup']);
  num get billDay => _num(raw['billDay']);
  num get dueDay => _num(raw['dueDay']);
  String? get dueDate => raw['dueDate'] == null ? null : _str(raw['dueDate']);

  /// 信用卡 CVV 安全码（仅信用卡使用；旧数据无此字段时为空串）。
  String get cvv => _str(raw['cvv']);

  /// 信用卡卡片有效期，格式 MM/YY（仅信用卡使用；旧数据无此字段时为空串）。
  String get cardExpiry => _str(raw['cardExpiry']);

  List<CurrencySub> get subs {
    final v = raw['subs'];
    if (v is List && v.isNotEmpty) {
      return [
        for (final e in v) CurrencySub(e is Map<String, dynamic> ? e : _map(e))
      ];
    }
    return [
      CurrencySub({'code': currency, 'balance': balance})
    ];
  }

  /// 账户自定汇率（null 表示沿用全局）
  Map<String, num>? get rates {
    final v = raw['rates'];
    if (v is! Map) return null;
    return {for (final e in v.entries) '${e.key}': _num(e.value)};
  }

  Map<String, num>? get limits {
    final v = raw['limits'];
    if (v is! Map) return null;
    return {for (final e in v.entries) '${e.key}': _num(e.value)};
  }

  bool get isDebt => type == 'credit' || type == 'payable';
  num? get topLevelLimit => raw['limit'] is num ? raw['limit'] as num : null;

  /// P2 C4：资产分项种类——'' 未分类 / 'fixed' 固定资产 / 'mortgage' 房贷 /
  /// 'auto' 车贷 / 'other' 其他。旧数据无此字段时为空，按账户类型推断，兼容。
  String get assetKind => _str(raw['assetKind']);

  /// P2 C5：逐资产估值历史，每条独立记录 {date, value, note}，不覆盖历史。
  List<Map<String, dynamic>> get valuations {
    final v = raw['valuations'];
    if (v is! List) return const [];
    return [for (final e in v) e is Map<String, dynamic> ? e : _map(e)];
  }

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Category {
  final Map<String, dynamic> raw;
  Category(this.raw);

  factory Category.fromJson(Map<String, dynamic> j) =>
      Category(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get name => _str(raw['name']);
  String get icon => _str(raw['icon']);
  String get type => _str(raw['type'], 'expense');
  String get color => _str(raw['color']);
  String? get parentId =>
      raw['parentId'] == null ? null : _str(raw['parentId']);

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 权益包（保险 / 信用卡赠送的券，如 128 元买 12 张满30减20充电券）。
/// 与 Record / Account 同构：包住原始 Map，字段走 getter，写回改 raw。
class BenefitPkg {
  final Map<String, dynamic> raw;
  BenefitPkg(this.raw);

  factory BenefitPkg.fromJson(Map<String, dynamic> j) =>
      BenefitPkg(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get name => _str(raw['name'], '权益券');

  /// 列表展示名：去掉名称末尾「（满31减30）」这类满减括号。
  /// 一个平台账户可能挂多张不同满减的券，满减属于券面细节，列表只露平台/券名称，
  /// 具体满减金额仍进券包详情查看。
  String get shortName {
    final s = name.replaceAll(RegExp(r'[（(]\s*满[^）)]*[）)]\s*$'), '').trim();
    return s.isEmpty ? name : s;
  }

  String get source => _str(raw['source']);

  /// 用 App 图标体系（cbadge:/lbadge:/emoji:/mat:），与分类图标一致
  String get icon => _str(raw['icon'], 'lbadge:⚡:#F0DBFA');
  String get purpose => _str(raw['purpose'], 'charge');

  /// 扣费卡片账户 id（买券时刷的卡，不等于券包归属）
  String? get cardId => raw['cardId'] == null ? null : _str(raw['cardId']);

  /// 券包归属的权益账户 id；新增独立字段，避免覆盖旧的 cardId。
  String? get ownerAccountId {
    final v = raw['ownerAccountId'];
    if (v == null) return null;
    final s = _str(v);
    return s.isEmpty ? null : s;
  }

  /// 归属账户：新数据优先 ownerAccountId，老数据回退 cardId。
  String? get linkedAccountId => ownerAccountId ?? cardId;
  num get cost => _num(raw['cost']);
  num get total => _num(raw['total']);

  /// 充电原价（券面满减的「满」）
  num get charge => _num(raw['charge']);

  /// 每券抵扣（券面满减的「减」）
  num get cut => _num(raw['cut']);
  num get perMonth => _num(raw['perMonth']) > 0 ? _num(raw['perMonth']) : 1;

  /// 老数据 / 外部导入的预估卖价；新表单不填，卖价以实际转卖流水为准
  num get sold => _num(raw['sold']);

  /// 单张自付 = 充电原价 − 抵扣（不为负）
  num get selfPay {
    final v = charge - cut;
    return v > 0 ? v : 0;
  }

  /// 首期时间（YYYY-MM-DD）：第一次发券日期；到期日按「首期时间 + 期数」自动推算。
  String? get firstIssueOn {
    final s = _str(raw['firstIssueOn']);
    return s.isEmpty ? null : s;
  }

  /// 旧数据手工设置的到期日（YYYY-MM-DD）；新口径优先用 firstIssueOn 自动推算。
  String? get expiresOn {
    final s = _str(raw['expiresOn']);
    return s.isEmpty ? null : s;
  }

  /// 是否已归档：券全部用完后自动归档，从主列表移出但保留在「已归档券包」入口。
  bool get archived => raw['archived'] == true;

  /// 购买账单是否已从账单页被删除（用于提示重新登记，不自动补账）。
  bool get purchaseUnlinked => raw['purchaseUnlinked'] == true;

  /// 历史重复编号迁移前的旧编号（仅迁移过的新记录带）。
  String? get legacyId {
    final s = _str(raw['legacyId']);
    return s.isEmpty ? null : s;
  }

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 代充单：一次充电转卖分「预存 / 部分退款 / 对方收款」三个阶段确认。
/// 各阶段真实账务由关联流水表达（benefitSaleId + benefitRole）；
/// 本对象保存约定金额、券包与账户归属，便于分阶段确认与整单撤销。
class BenefitSaleOrder {
  final Map<String, dynamic> raw;
  BenefitSaleOrder(this.raw);

  factory BenefitSaleOrder.fromJson(Map<String, dynamic> j) =>
      BenefitSaleOrder(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get pkgId => _str(raw['pkgId']);
  num get deposit => _num(raw['deposit']);
  num get charge => _num(raw['charge']);
  num get cut => _num(raw['cut']);

  /// 满减券门槛（满 X 的「X」）：关联券包取券面充电原价，独立满减券取填写门槛；
  /// 0 表示未使用满减券（兼容旧数据，旧单可由关联券包回退读取）。
  num get couponThreshold => _num(raw['couponThreshold']);
  bool get hasCoupon => cut > 0;
  num get selfPay => _num(raw['selfPay']);
  num get refund => _num(raw['refund']);

  /// 后续回款总额（收入）= 券卖出价 + 超出满减门槛部分。
  num get sale => _num(raw['sale']);

  /// 券卖出价（不含超出满减门槛部分）；0 表示旧流程直接登记的回款总额。
  num get salePrice => _num(raw['salePrice']);

  /// 是否已登记回款金额（新流程允许先登记电先充，回款后续再填）。
  bool get hasSale => sale > 0;
  String? get accountId =>
      raw['accountId'] == null || _str(raw['accountId']).isEmpty
          ? null
          : _str(raw['accountId']);
  String get ledger => _str(raw['ledger']);
  String get note => _str(raw['note']);
  String get date => _str(raw['date']);
  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Tag {
  final Map<String, dynamic> raw;
  Tag(this.raw);

  factory Tag.fromJson(Map<String, dynamic> j) =>
      Tag(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get name => _str(raw['name']);
  String get color => _str(raw['color']);

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Ledger {
  final Map<String, dynamic> raw;
  Ledger(this.raw);

  factory Ledger.fromJson(Map<String, dynamic> j) =>
      Ledger(Map<String, dynamic>.from(j));

  String get id => _str(raw['id']);
  String get name => _str(raw['name']);
  String get icon => _str(raw['icon']);
  bool get closed => _bool(raw['closed']);
  String? get closedAt =>
      raw['closedAt'] == null ? null : _str(raw['closedAt']);

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// settings 键多且两端都在演进，保留原始 Map，用 getter 读、整块写回。
class AppSettings {
  final Map<String, dynamic> raw;
  AppSettings(this.raw);

  String get baseCurrency => _str(raw['baseCurrency'], 'CNY');
  Map<String, dynamic> get rates => _map(raw['rates']);
  Map<String, dynamic>? get autoRates =>
      raw['autoRates'] is Map ? _map(raw['autoRates']) : null;

  /// 返回原始嵌套 Map（不是拷贝），保证 snapNet 写入能落回状态
  Map<String, dynamic> get netDaily {
    final v = raw['netDaily'];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{};
    raw['netDaily'] = m;
    return m;
  }

  bool get budgetEnabled => raw['budgetEnabled'] != false;

  /// 图表页入口开关（对齐 Web settings.statsEnabled）
  bool get statsEnabled => raw['statsEnabled'] != false;

  /// 图表卡片开关表：key -> bool（对齐 Web settings.chartCards）
  Map<String, dynamic> get chartCards {
    final v = raw['chartCards'];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{};
    raw['chartCards'] = m;
    return m;
  }

  /// 图表单项细节（对比 / 预测 / 条数，对齐 Web settings.chartOpts）
  Map<String, dynamic> get chartOpts {
    final v = raw['chartOpts'];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{};
    raw['chartOpts'] = m;
    return m;
  }

  bool chartCardOn(String key) => chartCards[key] != false;

  /// 账单页按日折叠状态：存已折叠的日期 key（YYYY-MM-DD）。
  /// 老数据无该键时为空集合（默认全展开），不影响历史数据。
  List<String> get billsCollapsedDays {
    final v = raw['billsCollapsedDays'];
    if (v is List) return v.whereType<String>().toList();
    return const <String>[];
  }

  set billsCollapsedDays(List<String> days) => raw['billsCollapsedDays'] = days;

  bool get categoryBudgetEnabled => raw['categoryBudgetEnabled'] == true;
  bool get autoRateEnabled => raw['autoRateEnabled'] != false;
  int get weekStart =>
      (raw['weekStart'] is num) ? (raw['weekStart'] as num).toInt() : 1;
  String get theme => _str(raw['theme'], 'light');

  // ---- 设置项（对齐 Web settings.*） ----
  String get accentColor => _str(raw['accentColor'], '#3F4F7A');
  bool get savingEnabled => raw['savingEnabled'] != false;
  bool get autoBackup => _bool(raw['autoBackup']);
  bool get passwordOn => _bool(raw['password']);
  String get pin => _str(raw['pin']);
  bool get faceId => _bool(raw['faceId']);
  String get language => _str(raw['language'], 'zh-Hans');
  bool get precisionMinute => raw['precisionMinute'] != false;
  bool get refundEnabled => raw['refundEnabled'] == true;
  Map<String, dynamic> get reminder => _map(raw['reminder']);

  /// 多账本切换（对齐 Web settings.ledgerEnabled，默认开启）
  bool get ledgerEnabled => raw['ledgerEnabled'] != false;

  /// 使用模式：'full' 完整模式（默认，全部功能）/ 'simple' 简易模式（仅记账相关）。
  /// 默认按完整模式处理，老数据没有该字段也不会受影响。
  String get appMode => _str(raw['appMode'], 'full');
  bool get simpleMode => appMode == 'simple';

  /// 资产管理偏好（对齐 Web 的 openAssetSheet）
  bool get assetsEnabled => raw['assetsEnabled'] != false;
  bool get showHiddenInEditor => _bool(raw['showHiddenInEditor']);

  /// 账户表单是否允许选择归属账本（默认关闭：账户归属当前账本）
  bool get accountLedgerSelectable => _bool(raw['accountLedgerSelectable']);
  String get priorityExpenseAccount => _str(raw['priorityExpenseAccount']);
  String get priorityIncomeAccount => _str(raw['priorityIncomeAccount']);

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Budget {
  final Map<String, dynamic> raw;
  Budget(this.raw);

  bool get enabled => raw['enabled'] != false;
  num get monthly => _num(raw['monthly']);

  /// P2 C1：各月预算历史 Map<'YYYY-MM', num>。旧数据没有该字段时为空，
  /// 预算读取回退到 monthly，保证向前兼容。
  Map<String, dynamic> get history =>
      raw['history'] is Map ? Map<String, dynamic>.from(raw['history']) : {};

  /// P2 C2：预算结转开关。旧数据缺失时为 false（保持原行为）。
  bool get carryOver => raw['carryOver'] == true;

  /// P2 C2：已累计到各月的结转金额 Map<'YYYY-MM', num>，可正可负。
  Map<String, dynamic> get carryMap =>
      raw['carryMap'] is Map ? Map<String, dynamic>.from(raw['carryMap']) : {};

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

class Profile {
  final Map<String, dynamic> raw;
  Profile(this.raw);

  String get name => _str(raw['name']);
  String get signature => _str(raw['signature']);

  /// 账号头像本地路径（由 AvatarService 落到应用文档目录），空表示用默认头像。
  String get avatarPath => _str(raw['avatarPath']);

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 包装列表的缓存 + id 索引（账户 / 分类 / 标签专用）。
///
/// 失效口径与 [RecordIndex] 一致：raw 列表身份、长度、元素身份任一变化即重建。
/// 元素身份能捕捉「编辑时把列表元素替换成新 map」；就地改字段时包装对象
/// 读穿同一个 raw map，天然读到最新值，不需要重建。
class _WrapIndex<T> {
  _WrapIndex(this._idOf);

  final String Function(T) _idOf;

  List<T>? _view;
  Map<String, T>? _byId;
  List? _src; // raw 列表引用（身份）
  int _len = -1;
  List? _elems; // 元素引用快照（捕捉元素被替换）

  bool _valid(List raw) {
    final v = _view;
    if (v == null || !identical(_src, raw) || _len != raw.length) return false;
    final els = _elems;
    if (els == null || els.length != raw.length) return false;
    for (var i = 0; i < raw.length; i++) {
      if (!identical(els[i], raw[i])) return false;
    }
    return true;
  }

  List<T> viewOf(dynamic rawList, T Function(Map<String, dynamic>) build) {
    if (rawList is! List) {
      _view = <T>[];
      return _view!;
    }
    if (_valid(rawList)) return _view!;
    return _rebuild(rawList, build);
  }

  Map<String, T> byIdOf(
      dynamic rawList, T Function(Map<String, dynamic>) build) {
    if (rawList is! List) {
      _byId = <String, T>{};
      return _byId!;
    }
    if (_valid(rawList)) return _byId!;
    _rebuild(rawList, build);
    return _byId!;
  }

  List<T> _rebuild(List raw, T Function(Map<String, dynamic>) build) {
    final out = <T>[];
    final byId = <String, T>{};
    final els = <dynamic>[];
    for (final e in raw) {
      els.add(e);
      if (e is Map<String, dynamic>) {
        final t = build(e);
        out.add(t);
        final id = _idOf(t);
        if (id.isNotEmpty) byId.putIfAbsent(id, () => t);
      } else if (e is Map) {
        final t = build(_map(e));
        out.add(t);
        final id = _idOf(t);
        if (id.isNotEmpty) byId.putIfAbsent(id, () => t);
      }
    }
    _view = out;
    _byId = byId;
    _src = raw;
    _len = raw.length;
    _elems = els;
    return out;
  }
}

/// 与 Web 端 localStorage 的 icost.web.state.v1 同构的整包状态
class IcostState {
  final Map<String, dynamic> raw;
  IcostState(this.raw);

  factory IcostState.fromJson(Map<String, dynamic> j) =>
      IcostState(Map<String, dynamic>.from(j));

  int get version =>
      (raw['version'] is num) ? (raw['version'] as num).toInt() : 1;

  /// 数据模型结构版本（P1-03 规范化）。
  ///
  /// 旧版本 JSON 没有该字段时为 0，读取与计算完全兼容（未知字段保留、缺失字段回退默认值），
  /// 由 [ensureModelSchema] / 启动迁移补写为当前版本，不删除任何历史字段。
  int get modelSchemaVersion => (raw['modelSchemaVersion'] is num)
      ? (raw['modelSchemaVersion'] as num).toInt()
      : 0;

  set modelSchemaVersion(int v) => raw['modelSchemaVersion'] = v;

  /// 多端同步的数据版本时间（ISO8601 UTC）。每次本机数据变更时前进；
  /// 同步时据此判断哪一侧更新（新胜旧）。老数据没有该字段时返回空串。
  String get syncUpdatedAt => _str(
      (raw['syncMeta'] is Map) ? (raw['syncMeta'] as Map)['updatedAt'] : null);
  void setSyncUpdatedAt(String value) {
    final m = raw['syncMeta'] is Map
        ? raw['syncMeta'] as Map<String, dynamic>
        : <String, dynamic>{};
    m['updatedAt'] = value;
    raw['syncMeta'] = m;
  }

  String get ledger => _str(raw['ledger'], '默认账本');
  String get theme => _str(raw['theme'], 'light');
  bool get hideAmounts => _bool(raw['hideAmounts']);
  num get createdAt => _num(raw['createdAt']);
  String? get lastBackup =>
      raw['lastBackup'] == null ? null : _str(raw['lastBackup']);

  List<Ledger> get ledgers => _view(raw['ledgers'], Ledger.new);
  List<Record> get records => _view(raw['records'], Record.new);

  // ── 账户 / 分类 / 标签 的包装缓存 ──
  //
  // 这三个列表在行渲染与搜索里被反复访问（每行 store.account() /
  // store.category() 一次，searchRecords 每条记录再各查一次），
  // 原来每次访问都重建 List + 包装对象，3000 条账单 × 每帧几十次
  // = 每秒几十万次分配，是列表滑动与搜索输入卡顿的主因之一。
  //
  // 缓存视图与 id 索引，失效口径与 RecordIndex 一致：
  // raw 列表身份 + 长度 + 元素身份任一变化即重建（元素被替换时能察觉）；
  // 元素就地改字段时包装对象读穿同一个 raw map，读到的就是最新值，无需重建。
  final _accIdx = _WrapIndex<Account>((a) => a.id);
  final _catIdx = _WrapIndex<Category>((c) => c.id);
  final _tagIdx = _WrapIndex<Tag>((t) => t.id);

  List<Account> get accounts => _accIdx.viewOf(raw['accounts'], Account.new);
  List<Category> get categories =>
      _catIdx.viewOf(raw['categories'], Category.new);
  List<Tag> get tags => _tagIdx.viewOf(raw['tags'], Tag.new);

  /// 权益包列表（买保险赠送的充电券等）。缓存口径与账户/分类一致。
  final _benefitIdx = _WrapIndex<BenefitPkg>((b) => b.id);
  List<BenefitPkg> get benefits =>
      _benefitIdx.viewOf(raw['benefits'], BenefitPkg.new);
  Map<String, BenefitPkg> get benefitById =>
      _benefitIdx.byIdOf(raw['benefits'], BenefitPkg.new);

  /// id → 账户（O(1)，替代 Store.account 的线性扫描）
  Map<String, Account> get accountById =>
      _accIdx.byIdOf(raw['accounts'], Account.new);

  /// id → 分类（O(1)，替代 Store.category 的线性扫描）
  Map<String, Category> get categoryById =>
      _catIdx.byIdOf(raw['categories'], Category.new);

  /// id → 标签（O(1)，替代 searchRecords 里每条记录的 where 扫描）
  Map<String, Tag> get tagById => _tagIdx.byIdOf(raw['tags'], Tag.new);

  /// 视图必须包住原始 Map（而不是拷贝），否则对记录 / 账户的写入不会落回 state
  ///
  /// 性能：这里只做「一次性类型转换」，不做逐 key 的字符串化拷贝。
  /// 原实现对每条记录都跑一遍 `map((k,v) => MapEntry('$k', v))`，
  /// 3000 条账单 × 每帧访问若干次 = 每秒几十万次 map 分配，是列表滑动卡顿的主因。
  /// key 本来就是 JSON 解析出来的 String，直接复用即可。
  List<T> _view<T>(dynamic list, T Function(Map<String, dynamic>) build) {
    if (list is! List) return <T>[];
    final out = <T>[];
    for (final e in list) {
      if (e is Map<String, dynamic>) {
        out.add(build(e));
      } else if (e is Map) {
        out.add(build(_map(e)));
      }
    }
    return out;
  }

  late final Budget budget = Budget(_lazyMap('budget'));
  late final AppSettings settings = AppSettings(_lazyMap('settings'));
  late final Profile profile = Profile(_lazyMap('profile'));

  Map<String, dynamic> _lazyMap(String key) {
    final v = raw[key];
    if (v is Map<String, dynamic>) return v;
    final m = <String, dynamic>{};
    raw[key] = m;
    return m;
  }

  List<Map<String, dynamic>> get templates => _maplist(raw['templates']);
  List<Map<String, dynamic>> get combos => _maplist(raw['combos']);
  List<Map<String, dynamic>> get periodic => _maplist(raw['periodic']);
  List<Map<String, dynamic>> get periodicBills =>
      _maplist(raw['periodicBills']);
  List<Map<String, dynamic>> get savingPlans => _maplist(raw['savingPlans']);

  Map<String, num> get categoryBudget => {
        for (final e in _map(raw['categoryBudget']).entries)
          e.key: _num(e.value)
      };

  /// 写回前整包拷贝，避免和正在展示的快照互相影响
  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 与 _view 同理：必须包住原始 Map（而不是拷贝），
/// 否则对分期 / 周期 / 存钱 / 模板规则的开关、进度修改不会落回 state。
List<Map<String, dynamic>> _maplist(dynamic v) => v is List
    ? [for (final e in v) e is Map<String, dynamic> ? e : _map(e)]
    : <Map<String, dynamic>>[];

/// 规范化信用卡有效期：接受 MM/YY、MMYY、MM/YYYY、M/YY 等写法，返回 'MM/YY'；
/// 无法识别（位数不对 / 月份不在 01–12）返回 null。空串由调用方自行放行。
String? normalizeCardExpiry(String input) {
  final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  String mm;
  String yy;
  if (digits.length == 3) {
    // 如 8/28 → 08/28
    mm = digits.substring(0, 1).padLeft(2, '0');
    yy = digits.substring(1);
  } else if (digits.length == 4) {
    mm = digits.substring(0, 2);
    yy = digits.substring(2);
  } else if (digits.length == 6) {
    // 如 08/2028 → 08/28
    mm = digits.substring(0, 2);
    yy = digits.substring(4);
  } else {
    return null;
  }
  final m = int.tryParse(mm);
  if (m == null || m < 1 || m > 12) return null;
  return '$mm/$yy';
}
