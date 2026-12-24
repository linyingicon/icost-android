/// 启动数据迁移的后台执行入口。
///
/// 历史问题：这些迁移原本在 [AppController._assemble] 里同步跑在主 isolate。
/// 一旦覆盖安装的真实老数据（有 RC 账单 / 周期账单 / 重复展示单）在其中某一步
/// 极慢甚至卡死，事件循环被占满 —— 看门狗 Timer 不触发、「跳过加载」按钮点不动、
/// notifyListeners 到不了，界面永久停在转圈页；而清数据是空数据，迁移瞬间完成。
///
/// 这里把全部迁移 + 到期补记做成纯 Dart 顶层函数，放到 compute isolate 执行。
/// 主线程只负责：先轻量装配让界面可交互，再 await 本函数（带硬超时），
/// 拿到结果后替换 state 并刷新。即使本函数在 isolate 里卡死，也只是后台线程，
/// 主界面始终可点、可退出，彻底根治「开屏转圈进不去」。
library;

import 'dart:convert';

import 'package:youshu_app/data/models/account_icons.dart';
import 'package:youshu_app/features/automation/domain/usecases/automation.dart';
import 'package:youshu_app/data/models/category_icons.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 迁移结果（以可序列化 Map 返回，供 compute 跨 isolate 传递）。
/// - state: 迁移后的完整状态 JSON
/// - generated: 周期/自动存钱生成的账单数
/// - autoArrived: 自动入账笔数
/// - postedRc: 积分到期转入笔数
Map<String, dynamic> runBootMigrations(String rawJson) {
  final decoded = jsonDecode(rawJson);
  final st = IcostState.fromJson(Map<String, dynamic>.from(
      (decoded as Map).map((k, v) => MapEntry('$k', v))));
  final r = _migrateState(st);
  return {
    'state': jsonEncode((r['state'] as IcostState).toJson()),
    'generated': r['generated'],
    'autoArrived': r['autoArrived'],
    'postedRc': r['postedRc'],
    'errors': r['errors'],
  };
}

/// 同 [runBootMigrations]，但直接接收状态 Map、直接返回迁移后的 IcostState：
/// 省去主线程对大 JSON 的 encode / decode（几十 MB 时会明显卡顿）。
Map<String, dynamic> runBootMigrationsEntry(Map<String, dynamic> data) {
  final st = IcostState.fromJson(Map<String, dynamic>.from(data));
  return _migrateState(st);
}

Map<String, dynamic> _migrateState(IcostState st) {
  final store = Store(st);
  final errors = <String>[];

  void safe(void Function() fn) {
    try {
      fn();
    } catch (e) {
      // 单项迁移失败不阻断其它步骤，但必须把失败信息带回主线程记录日志。
      errors.add('$e');
    }
  }

  // ---- 一次性 / 版本化迁移（逻辑与 AppController 内原实现一致） ----

  // 主题默认值
  safe(() {
    if (st.raw['themeDefaultFixed'] == true) return;
    if (st.theme == 'dark') st.raw['theme'] = 'light';
    st.raw['themeDefaultFixed'] = true;
  });

  // 强调色默认值
  safe(() {
    final s = st.settings.raw;
    final cur = '${s['accentColor'] ?? ''}'.toUpperCase();
    if (cur.isNotEmpty && cur != '#0A84FF' && cur != '#4B5563') return;
    s['accentColor'] = '#3F4F7A';
    st.raw['accentDefaultFixed'] = true;
  });

  // 账户品牌图标（v2）
  const brandSchema = kBrandIconSchemaVersionConst;
  safe(() {
    final applied = (st.raw['brandIconSchemaVersion'] as num?)?.toInt() ?? 0;
    if (applied >= brandSchema) return;
    for (final a in st.accounts) {
      final fixed = brandIconFor(a.name, a.type, a.icon);
      if (fixed != a.icon) a.raw['icon'] = fixed;
    }
    st.raw['brandIconSchemaVersion'] = brandSchema;
  });

  // 香港卡地区 / 多币种结构
  safe(() {
    if (st.raw['hkCardRegionFixed'] == true) return;
    for (final a in st.accounts) {
      if (a.type != 'fund' && a.type != 'credit') continue;
      if (store.regionOf(a) != 'hk') continue;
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
    st.raw['hkCardRegionFixed'] = true;
  });

  // 债务符号
  safe(() => store.fixDebtSign());

  // 默认分类图标线性化
  safe(() {
    if (st.raw['categoryIconsLinearized'] == true) return;
    linearizeDefaultCategoryIcons(st);
    st.raw['categoryIconsLinearized'] = true;
  });

  // 系统账单标记
  safe(() {
    if (st.raw['systemRecordFlagsFixed'] == true) return;
    store.normalizeSystemRecordFlags();
    st.raw['systemRecordFlagsFixed'] = true;
  });

  // 清内置演示账号
  safe(() {
    if (st.raw['demoCredentialCleared'] == true) return;
    final cb = st.settings.raw['cloudbase'];
    if (cb is Map && cb['loggedIn'] != true) {
      if ('${cb['username'] ?? ''}' == 'icost' &&
          '${cb['password'] ?? ''}' == 'Icost@2026') {
        cb['username'] = '';
        cb['password'] = '';
      }
    }
    st.raw['demoCredentialCleared'] = true;
  });

  // RC 档位比例
  safe(() {
    if (st.raw['rcChoiceRateFixed'] == true) return;
    store.recomputePendingRcPoints();
    st.raw['rcChoiceRateFixed'] = true;
  });

  // RC 账户改名
  safe(() {
    if (st.raw['rcAccountRenamed'] == true) return;
    for (final a in st.accounts) {
      if (a.type != 'rc') continue;
      if ('${a.name}'.trim() == '汇丰 Rewards') a.raw['name'] = 'Reward+';
    }
    st.raw['rcAccountRenamed'] = true;
  });

  // 规则规范化（含系统账单标记、RC 重算 / 展示单重建）—— 最重的一步
  const ruleSchema = kRuleSchemaVersionConst;
  safe(() {
    final applied = (st.raw['ruleSchemaVersion'] as num?)?.toInt() ?? 0;
    if (applied >= ruleSchema) return;
    store.normalizeRulesToCurrent();
    st.raw['ruleSchemaVersion'] = ruleSchema;
  });

  // 模型版本标记（与前台 MigrationController.ensureModelSchema 保持同一口径）
  safe(() => ModelSchemaUpgrader.ensure(st));

  // RC 余额校准
  safe(() => store.reconcileAllRcBalances());

  // 延迟到账支出改为「记账即扣原卡」：把升级前遗留、当初未扣款的待到账支出
  // 补扣到原卡。必须排在 runAutoArrivals() 之前，避免旧支出被自动登记到账后
  // 漏扣。总开关 + 记录级 settlementDebited 标记双重保证幂等。
  safe(() {
    if (st.raw['legacySettlementExpenseDebited'] != true) {
      store.backfillLegacySettlementDebits();
      st.raw['legacySettlementExpenseDebited'] = true;
    }
  });

  // ---- 到期补记 ----
  var generated = 0;
  var autoArrived = 0;
  var postedRc = 0;
  safe(() {
    generated = store.runPeriodic() + store.runAutoSaving();
  });
  safe(() {
    autoArrived = store.runAutoArrivals();
  });
  safe(() {
    postedRc = store.postPendingRcPoints();
  });

  return {
    'state': st,
    'generated': generated,
    'autoArrived': autoArrived,
    'postedRc': postedRc,
    'errors': errors,
  };
}
