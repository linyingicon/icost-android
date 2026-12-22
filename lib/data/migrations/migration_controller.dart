import 'package:youshu_app/core/logging/app_logger.dart';
import 'package:youshu_app/data/models/account_icons.dart';
import 'package:youshu_app/data/models/category_icons.dart' as cat_icons;
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 数据迁移控制器（P1-01 / P1-03，从 AppController 拆出）。
///
/// 全部迁移必须满足 P1 数据安全规则：
/// - 幂等：重复执行结果一致，且每项都有版本 / 标记位防重复；
/// - 不改写未知字段与用户自定义数据（只修旧版本遗留的默认值 / 缺失标记）；
/// - 单项失败不影响其它项，也不阻断启动（[_safe] 捕获并记录）；
/// - 只读保护期间（[_readOnly] 为 true）绝不落盘，避免空状态覆盖原数据。
class MigrationController {
  MigrationController({
    required Store? Function() storeOf,
    required bool Function() readOnlyOf,
    required void Function(IcostState state) saveNow,
  })  : _storeOf = storeOf,
        _readOnlyOf = readOnlyOf,
        _saveNow = saveNow;

  final Store? Function() _storeOf;
  final bool Function() _readOnlyOf;
  final void Function(IcostState state) _saveNow;

  /// 规则口径版本（与 `raw['ruleSchemaVersion']` 对应）。
  // v2：已入账的 RC 积分必须补「到账明细」流水
  // v4：修复 RC 零头把「累计余数」再次求和导致积分成倍多算
  // v5：旧版 RC 积分账单缺 rcCreditOf 源单关联
  // v6：清理误算到系统账单上的 RC 积分字段
  // v7：权益历史数据安全迁移（重复券包编号 / 旧代充流水多扣余额）
  // v8：2027 内地/澳门特别奖赏（须登记 + 月满 ¥3,000 门槛 + 月封顶 100 分）
  static const int kRuleSchemaVersion = kRuleSchemaVersionConst;
  static const int kBrandIconSchemaVersion = kBrandIconSchemaVersionConst;

  Store? get _store => _storeOf();
  bool get _readOnly => _readOnlyOf();

  void _safe(void Function() fn) {
    try {
      fn();
    } catch (e) {
      // 迁移失败不影响其它项与启动，但必须留日志便于排查（脱敏）。
      AppLogger.warn('迁移步骤失败: $e', scope: 'migration');
    }
  }

  /// 启动时执行全部迁移（顺序与历史一致）。
  void runAll(IcostState st) {
    _safe(() => fixThemeDefault(st));
    _safe(() => fixAccentDefault(st));
    _safe(() => fixAccountBrandIcons(st));
    _safe(() => fixHkCardRegion(st));
    _safe(() => fixDebtSign(st));
    _safe(() => linearizeDefaultCategoryIcons(st));
    _safe(() => fixSystemRecordFlags(st));
    _safe(() => clearBuiltinDemoCredential(st));
    _safe(() => fixRcChoiceRate(st));
    _safe(() => fixRcAccountName(st));
    _safe(() => fixMissingRecordIds(st));
    _safe(() => syncRulesToCurrent(st));
    _safe(() => _store?.reconcileAllRcBalances());
    _safe(() => ensureModelSchema(st));
  }

  /// 模型版本标记（P1-03）：幂等补齐，不删除任何历史字段。
  bool ensureModelSchema(IcostState st) {
    final changed = ModelSchemaUpgrader.ensure(st);
    if (changed && !_readOnly) _saveNow(st);
    return changed;
  }

  /// 一次性迁移：旧版本把演示种子里的深色主题带进了新装数据。
  void fixThemeDefault(IcostState st) {
    if (st.raw['themeDefaultFixed'] == true) return;
    if (st.theme == 'dark') st.raw['theme'] = 'light';
    st.raw['themeDefaultFixed'] = true;
    _saveNow(st);
  }

  /// 旧默认强调色（系统蓝 / 石墨灰）统一迁到黛蓝；用户自定义颜色不动。
  void fixAccentDefault(IcostState st) {
    final s = st.settings.raw;
    final cur = '${s['accentColor'] ?? ''}'.toUpperCase();
    if (cur.isNotEmpty && cur != '#0A84FF' && cur != '#4B5563') return;
    s['accentColor'] = '#3F4F7A';
    st.raw['accentDefaultFixed'] = true;
    _saveNow(st);
  }

  /// 把老数据里仍是 `svg:` 线性图标的账户升级为真实品牌图。
  void fixAccountBrandIcons(IcostState st) {
    final applied = (st.raw['brandIconSchemaVersion'] as num?)?.toInt() ?? 0;
    if (applied >= kBrandIconSchemaVersion) return;
    var changed = false;
    for (final a in st.accounts) {
      final fixed = brandIconFor(a.name, a.type, a.icon);
      if (fixed != a.icon) {
        a.raw['icon'] = fixed;
        changed = true;
      }
    }
    st.raw['brandIconSchemaVersion'] = kBrandIconSchemaVersion;
    if (changed) _saveNow(st);
  }

  /// 给老香港卡补「香港地区 + 多币种」结构（不动已有余额）。
  void fixHkCardRegion(IcostState st) {
    if (st.raw['hkCardRegionFixed'] == true) return;
    final s = _store;
    if (s != null) {
      for (final a in st.accounts) {
        if ((a.type != 'fund' && a.type != 'credit')) continue;
        if (s.regionOf(a) != 'hk') continue;
        a.raw['region'] = 'hk';
        final bal = a.balance;
        if (bal == 0 && a.raw['subs'] == null) {
          a.raw['subs'] = [
            {'code': 'CNY', 'balance': 0.0},
            {'code': 'HKD', 'balance': 0.0},
          ];
          a.raw['currency'] = 'CNY';
          a.raw['multiCur'] = true;
        }
      }
    }
    st.raw['hkCardRegionFixed'] = true;
    _saveNow(st);
  }

  /// 修复多币种拆分账户把欠款存成正数的问题（逻辑在 Store）。
  void fixDebtSign(IcostState st) {
    final s = _store;
    if (s == null || !s.fixDebtSign()) return;
    _saveNow(st);
  }

  /// 仍是旧版彩色插画图标的默认分类 → 新线性图标（用户手动选过的不动）。
  void linearizeDefaultCategoryIcons(IcostState st) {
    if (st.raw['categoryIconsLinearized'] == true) return;
    final changed = cat_icons.linearizeDefaultCategoryIcons(st);
    st.raw['categoryIconsLinearized'] = true;
    if (changed) _saveNow(st);
  }

  /// 给早期系统账单补「不计收支 / 不计预算」标记。
  void fixSystemRecordFlags(IcostState st) {
    if (st.raw['systemRecordFlagsFixed'] == true) return;
    final changed = _store?.normalizeSystemRecordFlags() ?? false;
    st.raw['systemRecordFlagsFixed'] = true;
    if (changed) _saveNow(st);
  }

  /// 清掉内置演示账号 icost / Icost@2026（仅未登录且仍是默认值时）。
  void clearBuiltinDemoCredential(IcostState st) {
    if (st.raw['demoCredentialCleared'] == true) return;
    final cb = st.settings.raw['cloudbase'];
    if (cb is Map && cb['loggedIn'] != true) {
      if ('${cb['username'] ?? ''}' == 'icost' &&
          '${cb['password'] ?? ''}' == 'Icost@2026') {
        cb['username'] = '';
        cb['password'] = '';
        _saveNow(st);
      }
    }
    st.raw['demoCredentialCleared'] = true;
  }

  /// 最红自主奖赏改为按 2% 比例重算未入账积分（已入账保持原样）。
  void fixRcChoiceRate(IcostState st) {
    if (st.raw['rcChoiceRateFixed'] == true) return;
    final changed = _store?.recomputePendingRcPoints() ?? false;
    st.raw['rcChoiceRateFixed'] = true;
    if (changed) _saveNow(st);
  }

  /// 旧名「汇丰 Rewards」积分账户更名为「Reward+」。
  void fixRcAccountName(IcostState st) {
    if (st.raw['rcAccountRenamed'] == true) return;
    var changed = false;
    for (final a in st.accounts) {
      if (a.type != 'rc') continue;
      if (a.name.trim() == '汇丰 Rewards') {
        a.raw['name'] = 'Reward+';
        changed = true;
      }
    }
    st.raw['rcAccountRenamed'] = true;
    if (changed) _saveNow(st);
  }

  /// 修复 v1.6.6 换汇损益等从属账单漏写 id，导致点进去显示「账单不存在」。
  /// 幂等：没有空 id 时不落盘；导入 / 恢复进来的脏数据也会在启动时补好。
  void fixMissingRecordIds(IcostState st) {
    final store = _store;
    if (store == null) return;
    final fixed = store.repairMissingRecordIds();
    if (fixed > 0 && !_readOnly) _saveNow(st);
  }

  /// 老数据规则同步（版本化、幂等，恢复 / 导入的老数据也会触发）。
  void syncRulesToCurrent(IcostState st) {
    final applied = (st.raw['ruleSchemaVersion'] as num?)?.toInt() ?? 0;
    if (applied >= kRuleSchemaVersion) return;
    final changed = _store?.normalizeRulesToCurrent() ?? false;
    st.raw['ruleSchemaVersion'] = kRuleSchemaVersion;
    if (changed) _saveNow(st);
  }
}
