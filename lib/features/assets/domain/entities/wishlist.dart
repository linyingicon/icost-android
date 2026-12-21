import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 愿望清单：想买的东西 + 目标金额 + 优先级 + 状态。
///
/// 数据存在 state.raw['wishlist']，随备份、导出、云同步走，零协议改动。
/// 字段：id, title, note, amount(目标金额), priority(high/mid/low),
///       status(want/bought/dropped), targetDate(期望日期，可空),
///       createdAt, doneAt
class WishItem {
  final Map<String, dynamic> raw;
  WishItem(this.raw);

  factory WishItem.fromJson(Map<String, dynamic> j) =>
      WishItem(Map<String, dynamic>.from(j));

  String get id => '${raw['id'] ?? ''}';
  String get title => '${raw['title'] ?? ''}';
  String get note => '${raw['note'] ?? ''}';
  num get amount => raw['amount'] is num ? raw['amount'] : 0;
  String get priority => '${raw['priority'] ?? 'mid'}';
  String get status => '${raw['status'] ?? 'want'}';
  String get targetDate => '${raw['targetDate'] ?? ''}';
  String get createdAt => '${raw['createdAt'] ?? ''}';
  String get doneAt => '${raw['doneAt'] ?? ''}';

  /// 关联账单 id（标记已购时自动生成支出账单后写回），空表示未关联。
  String get recordId => '${raw['recordId'] ?? ''}';
  num get boughtAmount => raw['boughtAmount'] is num ? raw['boughtAmount'] : 0;
  String get boughtAccountId => '${raw['boughtAccountId'] ?? ''}';

  bool get isBought => status == 'bought';
  bool get isDropped => status == 'dropped';
  bool get isWant => status == 'want';

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}

/// 愿望清单读写扩展：写操作直接改 state Map，调用方 commit() 落盘。
extension WishlistStore on Store {
  List<Map<String, dynamic>> get wishMaps => state.raw['wishlist'] is List
      ? [
          for (final e in (state.raw['wishlist'] as List))
            e is Map<String, dynamic> ? e : Map<String, dynamic>.from(e as Map)
        ]
      : <Map<String, dynamic>>[];

  List<WishItem> get wishes => wishMaps.map(WishItem.new).toList();

  /// 排序：想要在前（优先级 high>mid>low、金额大在前），已购/放弃垫底。
  List<WishItem> sortedWishes() {
    const rank = {'high': 0, 'mid': 1, 'low': 2};
    const statusRank = {'want': 0, 'bought': 1, 'dropped': 2};
    final list = wishes;
    list.sort((a, b) {
      final s =
          (statusRank[a.status] ?? 9).compareTo(statusRank[b.status] ?? 9);
      if (s != 0) return s;
      final p = (rank[a.priority] ?? 9).compareTo(rank[b.priority] ?? 9);
      if (p != 0) return p;
      final amt = b.amount.compareTo(a.amount);
      if (amt != 0) return amt;
      return a.createdAt.compareTo(b.createdAt);
    });
    return list;
  }

  void addWish(Map<String, dynamic> data) {
    ((state.raw['wishlist'] ??= <Map<String, dynamic>>[]) as List)
        .add(Map<String, dynamic>.from(data));
  }

  void updateWish(String id, Map<String, dynamic> patch) {
    for (final m in wishMaps) {
      if ('${m['id']}' == id) {
        m.addAll(patch);
        return;
      }
    }
  }

  void setWishStatus(String id, String status, {String? today}) {
    final day = today ?? DateTime.now().toIso8601String();
    for (final m in wishMaps) {
      if ('${m['id']}' == id) {
        m['status'] = status;
        m['doneAt'] = status == 'want' ? '' : day;
        // 移回想要时清除记账关联，避免下次标记已购又预填旧账单（账单本身保留，不擅自删除）。
        if (status == 'want') {
          m.remove('recordId');
          m.remove('boughtAmount');
          m.remove('boughtAccountId');
        }
        return;
      }
    }
  }

  void removeWish(String id) {
    final list = state.raw['wishlist'];
    if (list is! List) return;
    list.removeWhere((e) => '${e is Map ? e['id'] : ''}' == id);
  }

  /// 标记愿望已购，并生成一笔真实支出账单（扣减账户余额），把账单 id 写回愿望建立关联。
  /// 返回生成的账单记录；amount<=0 或愿望不存在时返回 null 且不改动任何数据。
  /// 调用方负责 commit() 落盘。
  Record? markWishBoughtWithRecord({
    required String wishId,
    required String accountId,
    required num amount,
    String? catId,
    String? date,
    String? note,
  }) {
    if (amount <= 0) return null;
    WishItem? target;
    for (final w in wishes) {
      if (w.id == wishId) {
        target = w;
        break;
      }
    }
    if (target == null) return null;
    final rec = addRecord(<String, dynamic>{
      'type': 'expense',
      'amount': amount,
      'accountId': accountId,
      'catId': (catId == null || catId.isEmpty) ? 'shopping' : catId,
      'note':
          (note ?? '').trim().isEmpty ? '愿望清单：${target.title}' : note!.trim(),
      if (date != null && date.isNotEmpty) 'date': date,
    });
    // 写回愿望：状态 + 关联账单 + 实际成交金额 / 账户，便于反向追溯。
    for (final m in wishMaps) {
      if ('${m['id']}' == wishId) {
        m['status'] = 'bought';
        m['doneAt'] = date != null && date.isNotEmpty
            ? date
            : DateTime.now().toIso8601String();
        m['recordId'] = rec.id;
        m['boughtAmount'] = amount;
        m['boughtAccountId'] = accountId;
        break;
      }
    }
    return rec;
  }
}

/// 愿望清单汇总：总目标、已完成金额/数量、待实现金额/数量。
class WishSummary {
  final double total;
  final double boughtAmount;
  final double wantAmount;
  final int totalCount;
  final int boughtCount;
  final int wantCount;

  WishSummary({
    required this.total,
    required this.boughtAmount,
    required this.wantAmount,
    required this.totalCount,
    required this.boughtCount,
    required this.wantCount,
  });

  /// 实现率：已购金额 / 总金额（0~1）
  double get progress => total > 0 ? boughtAmount / total : 0;
}

/// 汇总计算（独立函数便于测试）
WishSummary summarizeWishes(List<WishItem> wishes) {
  var total = 0.0;
  var bought = 0.0;
  var want = 0.0;
  var boughtN = 0;
  var wantN = 0;
  for (final w in wishes) {
    final a = w.amount.toDouble();
    total += a;
    if (w.isBought) {
      bought += a;
      boughtN++;
    } else if (w.isWant) {
      want += a;
      wantN++;
    }
  }
  return WishSummary(
    total: total,
    boughtAmount: bought,
    wantAmount: want,
    totalCount: wishes.length,
    boughtCount: boughtN,
    wantCount: wantN,
  );
}
