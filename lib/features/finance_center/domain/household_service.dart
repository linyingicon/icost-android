/// 家庭共享账本领域服务：成员角色权限、记录归属、家庭收支统计。
///
/// 数据模型：
/// - householdMembers：成员（owner / admin / member / viewer），settings.activeMemberId 为当前成员；
/// - 账本 raw.scope = 'shared'（默认）| 'private'，private 仅 ownerMemberId 可见；
///   共享账本可选 memberIds 限定可见成员；viewer 角色只读（canEditRecords=false）。
/// - 账户 raw.scope = 'shared' | 'private' + ownerMemberId（私有账户仅所有者可见）；
/// - 记录 raw.memberId 归属成员（缺省按 账户所有者 → 账本所有者 → owner 成员 推断）。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

class MemberStat {
  final String memberId;
  final String name;
  final String role;
  final double income;
  final double expense;
  final int count;

  const MemberStat({
    required this.memberId,
    required this.name,
    required this.role,
    required this.income,
    required this.expense,
    required this.count,
  });

  double get balance => round2(income - expense);
}

class HouseholdStats {
  final String month;
  final List<MemberStat> byMember;
  final double totalIncome;
  final double totalExpense;
  final int recordCount;

  const HouseholdStats({
    required this.month,
    required this.byMember,
    required this.totalIncome,
    required this.totalExpense,
    required this.recordCount,
  });
}

class HouseholdService {
  HouseholdService._();

  static const List<String> roles = ['owner', 'admin', 'member', 'viewer'];

  static String roleLabel(String role) {
    switch (role) {
      case 'owner':
        return '所有者';
      case 'admin':
        return '管理员';
      case 'viewer':
        return '只读成员';
      case 'member':
      default:
        return '成员';
    }
  }

  static String roleHint(String role) {
    switch (role) {
      case 'owner':
        return '全部权限：管理成员、共享设置、记账与查看共享账本';
      case 'admin':
        return '可管理共享设置、查看全部共享账本并记账';
      case 'viewer':
        return '只读：可查看共享账本，不能新增或修改账单';
      case 'member':
      default:
        return '可查看共享账本与自己的私人账本并记账';
    }
  }

  static bool isOwnerOrAdmin(Store store, [String? memberId]) {
    final m = store.householdMemberById(memberId ?? store.activeMemberId);
    final r = '${m?['role'] ?? 'owner'}';
    return r == 'owner' || r == 'admin';
  }

  static bool canManageMembers(Store store) => isOwnerOrAdmin(store);

  static bool canChangeSharing(Store store) => isOwnerOrAdmin(store);

  /// viewer 只读：不能新增 / 修改账单。
  static bool canWrite(Store store) => store.activeMemberRole != 'viewer';

  static String ownerMemberId(Store store) {
    for (final m in store.householdMembers) {
      if ('${m['role']}' == 'owner') return '${m['id']}';
    }
    return store.householdMembers.isEmpty ? '' : '${store.householdMembers.first['id']}';
  }

  /// 一条账单归属的成员：raw.memberId → 账户所有者 → 账本所有者 → owner 成员。
  static String memberIdOfRecord(Store store, Record r) {
    final direct = '${r.raw['memberId'] ?? ''}';
    if (direct.isNotEmpty && store.householdMemberById(direct) != null) return direct;
    if (!store.householdEnabled) return direct;
    final acc = r.accountId.isEmpty ? null : store.account(r.accountId);
    final accOwner = '${acc?.raw['ownerMemberId'] ?? ''}';
    if (accOwner.isNotEmpty && store.householdMemberById(accOwner) != null) return accOwner;
    for (final l in store.state.ledgers) {
      if (l.name == r.ledger) {
        final lo = '${l.raw['ownerMemberId'] ?? ''}';
        if (lo.isNotEmpty && store.householdMemberById(lo) != null) return lo;
      }
    }
    return ownerMemberId(store);
  }

  /// 当前成员可见的账单（按成员权限过滤账本与私有账户）。
  static List<Record> visibleRecords(Store store, {String? memberId}) {
    final mid = memberId ?? store.activeMemberId;
    if (!store.householdEnabled || mid == null) return store.records;
    return store.records.where((r) {
      if (!store.canAccessLedger(r.ledger, memberId: mid)) return false;
      if (r.accountId.isNotEmpty) {
        final a = store.account(r.accountId);
        if (a != null && !store.canAccessAccount(a, memberId: mid)) return false;
      }
      return true;
    }).toList();
  }

  /// 家庭统计：某月各成员收入 / 支出（按当前成员可见范围）。
  static HouseholdStats stats(Store store, String ym, {DateTime? now}) {
    final recs = visibleRecords(store)
        .where((r) => r.monthKey == ym)
        .toList();
    final statRecs = store.statRecords(recs);
    final sums = <String, List<double>>{}; // id -> [income, expense, count]
    final counts = <String, int>{};
    for (final r in statRecs) {
      final mid = memberIdOfRecord(store, r);
      final slot = sums.putIfAbsent(mid, () => [0.0, 0.0]);
      counts[mid] = (counts[mid] ?? 0) + 1;
      final amt = store.statBaseOf(r);
      if (r.isDiscount) {
        slot[0] += amt;
      } else if (r.type == 'income') {
        slot[0] += amt;
      } else if (r.type == 'expense') {
        slot[1] += amt;
      }
    }
    final byMember = <MemberStat>[];
    for (final m in store.householdMembers) {
      final id = '${m['id']}';
      final slot = sums[id] ?? [0.0, 0.0];
      byMember.add(MemberStat(
        memberId: id,
        name: '${m['name'] ?? ''}',
        role: '${m['role'] ?? 'member'}',
        income: round2(slot[0]),
        expense: round2(slot[1]),
        count: counts[id] ?? 0,
      ));
    }
    // 没有成员的旧账单归属（memberId 为空或成员已删）归到「其他」
    sums.forEach((mid, slot) {
      if (store.householdMemberById(mid) != null) return;
      byMember.add(MemberStat(
        memberId: mid,
        name: mid.isEmpty ? '未归属' : '已移除成员',
        role: 'member',
        income: round2(slot[0]),
        expense: round2(slot[1]),
        count: counts[mid] ?? 0,
      ));
    });
    byMember.sort((a, b) => b.expense.compareTo(a.expense));
    final totalIn = byMember.fold(0.0, (s, m) => s + m.income);
    final totalOut = byMember.fold(0.0, (s, m) => s + m.expense);
    return HouseholdStats(
      month: ym,
      byMember: byMember,
      totalIncome: round2(totalIn),
      totalExpense: round2(totalOut),
      recordCount: statRecs.length,
    );
  }

  /// 家庭账本共享概况（仅当前成员可见的账本）。
  static ({int shared, int privateOwn, int total}) ledgerCounts(Store store) {
    var shared = 0;
    var priv = 0;
    for (final l in store.visibleLedgers) {
      if ('${l.raw['scope'] ?? 'shared'}' == 'private') {
        priv++;
      } else {
        shared++;
      }
    }
    return (shared: shared, privateOwn: priv, total: shared + priv);
  }

  static String monthLabel(String ym) => ym;
}

/// 家庭共享说明（界面提示用）。
class HouseholdNotes {
  HouseholdNotes._();
  static const String syncNote =
      '家庭账本数据保存在本机加密账本中；多设备之间通过既有的 WebDAV / 云同步交换数据，'
      '同一记录被两位成员先后修改时，后提交者会收到冲突提示，由用户选择保留本机或远端版本，不会静默覆盖。';
  static const String permissionNote =
      '所有者 / 管理员可管理成员与共享设置；普通成员可记账并查看共享账本；只读成员不能新增或修改账单；'
      '私人账本与私有账户仅其所有者可见。';
}

/// 让 date_keys 在本文件被引用（防误删 import 后日期工具缺失）。
String householdMonthKey(DateTime d) => monthKeyOf(d);