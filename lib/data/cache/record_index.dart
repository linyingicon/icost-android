import 'package:youshu_app/data/models/models.dart';

/// 账单索引缓存。
///
/// 背景：`IcostState.records` 每次访问都会把 raw list 重新映射成
/// `List<Record>`——一次全量对象重建。App 里一个页面会反复访问几十次
/// （列表、统计、图表、余额核对），账单上千条时这是明显的卡顿来源。
///
/// 这里按「内容签名」做缓存：签名由 raw list 的长度 + 引用身份 + 版本号
/// 共同决定，任何增删改都会让签名变化，缓存自动失效。这样不依赖调用方
/// 记得手动清缓存，也不会出现脏数据。
class RecordIndex {
  /// 缓存的原始记录列表引用（同一份 raw list 对象 = 同一份数据）
  final List? source;

  /// 建索引时原始列表长度（O(1) 陈旧检测用）
  final int sourceLength;

  /// 构建时使用的当前账本名（账本切换后需要重建分组）
  final String ledgerName;

  final List<Record> records;

  /// id → 记录
  final Map<String, Record> byId;

  /// 账单所属账户 id → 该账户下的记录
  final Map<String, List<Record>> byAccount;

  /// 账户 id（rcAccountId）→ RC 积分相关记录
  final Map<String, List<Record>> byRcAccount;

  /// 账本名 → 记录
  final Map<String, List<Record>> byLedger;

  /// 'yyyy-MM' → 记录
  final Map<String, List<Record>> byMonth;

  /// 未到账主单 id 集合
  final Set<String> pendingParentIds;

  /// 未到账主单对应的记录（用于检测状态是否被就地翻转）
  final List<Record> pendingRecords;

  /// 有从属账单（优惠 / 手续费）的主单 id 集合
  final Set<String> companionIds;

  /// 建索引时每条记录的从属指向快照：`companionOf` 会被就地改写
  /// （AA 编辑重建时把子单指向新主单），元素身份不变也必须能察觉
  final List<String?> companionSnaps;

  /// 带 rcAccountId 的记录（积分链路专用）
  final List<Record> rcRecords;

  /// 建索引时的分组键快照：用于检测「就地改字段」导致的分组失效
  final List<_IndexKey> keys;

  /// 建索引时每条记录的待到账标记快照
  final List<bool> pendingFlags;

  RecordIndex._(
    this.source,
    this.sourceLength,
    this.ledgerName,
    this.records,
    this.byId,
    this.byAccount,
    this.byRcAccount,
    this.byLedger,
    this.byMonth,
    this.pendingParentIds,
    this.pendingRecords,
    this.companionIds,
    this.companionSnaps,
    this.rcRecords,
    this.keys,
    this.pendingFlags,
  );

  /// 由原始列表构建索引。
  ///
  /// [ledger] 为当前账本名，用于把「账本字段为空」的旧数据归到当前账本，
  /// 与 `Store.currentLedgerRecords` 的口径保持一致。
  factory RecordIndex.build(List? rawList, String currentLedger) {
    final records = <Record>[];
    final byId = <String, Record>{};
    final byAccount = <String, List<Record>>{};
    final byRcAccount = <String, List<Record>>{};
    final byLedger = <String, List<Record>>{};
    final byMonth = <String, List<Record>>{};
    final pending = <String>{};
    final pendingRecords = <Record>[];
    final companionIds = <String>{};
    final companionSnaps = <String?>[];
    final rcRecords = <Record>[];
    final keys = <_IndexKey>[];
    final pendingFlags = <bool>[];

    if (rawList is List) {
      for (final e in rawList) {
        if (e is! Map) continue;
        final m = e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e);
        final r = Record(m);
        records.add(r);
        final id = r.id;
        if (id.isNotEmpty) byId[id] = r;

        final accId = r.accountId;
        if (accId.isNotEmpty) {
          (byAccount[accId] ??= <Record>[]).add(r);
        }

        final rcId = '${r.raw['rcAccountId'] ?? ''}';
        if (rcId.isNotEmpty) {
          (byRcAccount[rcId] ??= <Record>[]).add(r);
          rcRecords.add(r);
        }

        final led = r.ledger.isEmpty ? currentLedger : r.ledger;
        (byLedger[led] ??= <Record>[]).add(r);

        final mk = r.monthKey;
        if (mk.isNotEmpty) (byMonth[mk] ??= <Record>[]).add(r);

        pendingFlags.add(r.pendingSettlement || r.pendingTransfer);
        final parent = r.companionOf;
        companionSnaps.add(parent);
        if (parent != null && parent.isNotEmpty) companionIds.add(parent);
        keys.add(_IndexKey(
          r.ledger,
          r.date,
          r.accountId,
          '${r.raw['rcAccountId'] ?? ''}',
          mk,
        ));

        if (r.pendingSettlement || r.pendingTransfer) {
          pending.add(id);
          pendingRecords.add(r);
        }
      }
    }

    return RecordIndex._(
      rawList,
      rawList is List ? rawList.length : 0,
      currentLedger,
      records,
      byId,
      byAccount,
      byRcAccount,
      byLedger,
      byMonth,
      pending,
      pendingRecords,
      companionIds,
      companionSnaps,
      rcRecords,
      keys,
      pendingFlags,
    );
  }

  static String _signatureOf(List? rawList) {
    if (rawList == null) return 'null';
    // 列表身份 + 每个元素 map 的身份。
    //
    // 编辑账单时是把列表元素替换成一个新的 map（长度不变、list 身份不变），
    // 只看长度 + list 身份会漏掉这种修改，缓存就会返回旧数据。
    // 元素身份变化能可靠地捕捉到替换；就地修改同一个 map 的字段时，
    // Record 包的是原始 map 引用，读取到的就是最新值，无需重建。
    final buf = StringBuffer('${identityHashCode(rawList)}:${rawList.length}');
    for (final e in rawList) {
      buf.write(':');
      buf.write(identityHashCode(e));
    }
    return buf.toString();
  }

  /// 内容签名：列表身份 + 元素身份。任一变化即表示数据已变，缓存需重建。
  static String signatureOf(List? rawList) => _signatureOf(rawList);

  /// 快速判定：raw 列表内容是否与快照一致。
  ///
  /// 两类变化都要能捕捉到：
  /// 1. 元素被替换（编辑账单时列表元素换成新 map）——比对元素身份；
  /// 2. 元素被就地修改（改字段）——比对分组键（账本 / 日期 / 账户 / RC 账户）
  ///    与待到账标记，因为这些字段决定索引的分组归属与统计口径。
  /// 其余字段（金额、备注等）就地修改时，Record 包的是同一个 map 引用，
  /// 读到的就是最新值，不需要重建。
  bool matchesSnapshot(List? rawList) {
    if (rawList == null) return source == null;
    if (!identical(rawList, source)) return false;
    final n = rawList.length;
    if (n != records.length) return false;
    // 单遍校验：元素身份 + 分组键 + 待到账标记一次扫完，避免遍历两遍 n。
    for (var i = 0; i < n; i++) {
      // 元素身份必须全一致：编辑账单时列表元素会被换成新 map。
      if (!identical(rawList[i], records[i].raw)) return false;
      final r = records[i];
      final k = keys[i];
      // 分组键就地改过后归属会变，索引必须重建。
      if (r.ledger != k.ledger) return false;
      if (r.date != k.date) return false;
      if (r.accountId != k.accountId) return false;
      if ('${r.raw['rcAccountId'] ?? ''}' != k.rcAccountId) return false;
      // 待到账标记是就地翻转的：主单到账后 pendingSettlement 变 false，
      // 这里必须能察觉到，否则统计口径会一直停在「未到账」。
      final nowPending = r.pendingSettlement || r.pendingTransfer;
      if (nowPending != pendingFlags[i]) return false;
      // 从属指向也会被就地改写（AA 编辑重建时子单换主单 id），
      // 不察觉的话「随主单到账」标注会停在旧主单上。
      if (r.companionOf != companionSnaps[i]) return false;
    }
    return true;
  }

  /// 当前账本下的记录
  List<Record> ledgerRecords(String currentLedger) =>
      byLedger[currentLedger] ?? const <Record>[];

  /// 某月的记录
  List<Record> monthRecords(String month) => byMonth[month] ?? const <Record>[];

  /// 某账户下的记录
  List<Record> accountRecords(String accountId) =>
      byAccount[accountId] ?? const <Record>[];

  /// RC 账户下的积分记录
  List<Record> rcAccountRecords(String rcId) =>
      byRcAccount[rcId] ?? const <Record>[];
}

/// 索引分组键快照
class _IndexKey {
  final String ledger;
  final String date;
  final String accountId;
  final String rcAccountId;
  final String monthKey;

  const _IndexKey(
    this.ledger,
    this.date,
    this.accountId,
    this.rcAccountId,
    this.monthKey,
  );
}
