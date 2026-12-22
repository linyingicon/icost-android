/// AI 智能记账：本地规则解析引擎（不依赖外部 API / 网络）。
///
/// 能真实工作的部分：
/// - 自然语言文本 → 金额 / 收支类型 / 日期 / 商户 / 备注 / 推荐分类 / 置信度；
/// - 小票 / 发票文字（从剪贴板或其他 OCR 结果粘贴）→ 商户 / 实付金额 / 日期 / 品项；
/// - 重复记账候选检测（同日 ±1 天、同金额、同类）。
/// 外部依赖（未集成，界面明确提示，不伪造结果）：
/// - 拍照 OCR：需要 OCR SDK / 云端票据识别 API 与密钥；
/// - 语音转文字：需要系统语音识别插件与麦克风权限。
/// 解析结果只是「草稿」，必须由用户确认后才会写入账本，绝不自动改历史账单。
library;

import 'package:youshu_app/core/utils/date_keys.dart';
import 'package:youshu_app/core/utils/money.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/import_export/domain/usecases/csv_import.dart';

class BookkeepingDraft {
  final String type; // expense / income
  final int amountCents;
  final String currency;
  final String date; // yyyy-MM-dd
  final String merchant;
  final String note;
  final String catId;
  final double confidence; // 0..1
  final String raw;
  final bool amountFound;

  const BookkeepingDraft({
    required this.type,
    required this.amountCents,
    required this.currency,
    required this.date,
    required this.merchant,
    required this.note,
    required this.catId,
    required this.confidence,
    required this.raw,
    required this.amountFound,
  });

  BookkeepingDraft copyWith({
    String? type,
    int? amountCents,
    String? currency,
    String? date,
    String? merchant,
    String? note,
    String? catId,
    double? confidence,
  }) =>
      BookkeepingDraft(
        type: type ?? this.type,
        amountCents: amountCents ?? this.amountCents,
        currency: currency ?? this.currency,
        date: date ?? this.date,
        merchant: merchant ?? this.merchant,
        note: note ?? this.note,
        catId: catId ?? this.catId,
        confidence: confidence ?? this.confidence,
        raw: raw,
        amountFound: amountFound || amountCents != null,
      );
}

class DuplicateCandidate {
  final String recordId;
  final String note;
  final double amount;
  final String date;
  final String reason;
  const DuplicateCandidate({
    required this.recordId,
    required this.note,
    required this.amount,
    required this.date,
    required this.reason,
  });
}

class SmartBookkeeping {
  SmartBookkeeping._();

  static const List<String> _incomeWords = [
    '收入', '工资', '薪资', '薪水', '奖金', '分红', '利息', '收到', '收款', '入账',
    '报销', '退款', '退回', '返现', '赚了', '赚到', '卖了', '卖出', '中奖', '红包',
  ];
  static const List<String> _expenseWords = [
    '花了', '花', '买了', '买', '付了', '付', '交了', '交', '吃', '喝', '充了', '充',
    '消费', '支出', '打车', '加油', '订了', '缴', '还了', '转出',
  ];

  /// 已知商户关键词 → (显示名, 推荐分类 guessId)。
  static const List<List<String>> _merchants = [
    ['星巴克', '星巴克', 'food'], ['瑞幸', '瑞幸咖啡', 'food'], ['肯德基', '肯德基', 'food'],
    ['麦当劳', '麦当劳', 'food'], ['海底捞', '海底捞', 'food'], ['喜茶', '喜茶', 'food'],
    ['蜜雪冰城', '蜜雪冰城', 'food'], ['美团外卖', '美团外卖', 'food'], ['美团', '美团', 'food'],
    ['饿了么', '饿了么', 'food'], ['盒马', '盒马', 'shopping'], ['山姆', '山姆会员店', 'shopping'],
    ['永辉', '永辉超市', 'shopping'], ['沃尔玛', '沃尔玛', 'shopping'], ['超市', '超市', 'shopping'],
    ['滴滴', '滴滴出行', 'transport'], ['高德打车', '高德打车', 'transport'], ['打车', '打车', 'transport'],
    ['地铁', '地铁', 'transport'], ['公交', '公交', 'transport'], ['高铁', '高铁', 'transport'],
    ['机票', '机票', 'travel'], ['中石化', '中国石化', 'transport'], ['中石油', '中国石油', 'transport'],
    ['加油站', '加油站', 'transport'], ['停车', '停车', 'transport'],
    ['淘宝', '淘宝', 'shopping'], ['天猫', '天猫', 'shopping'], ['京东', '京东', 'shopping'],
    ['拼多多', '拼多多', 'shopping'], ['抖音商城', '抖音商城', 'shopping'], ['闲鱼', '闲鱼', 'shopping'],
    ['苹果', 'Apple', 'shopping'], ['Apple', 'Apple', 'shopping'],
    ['中国移动', '中国移动', 'comm'], ['中国联通', '中国联通', 'comm'], ['中国电信', '中国电信', 'comm'],
    ['话费', '话费', 'comm'], ['宽带', '宽带', 'comm'], ['流量', '流量', 'comm'],
    ['房租', '房租', 'house'], ['物业', '物业费', 'house'], ['水费', '水费', 'house'],
    ['电费', '电费', 'house'], ['燃气', '燃气费', 'house'], ['煤气', '燃气费', 'house'],
    ['医院', '医院', 'medical'], ['药店', '药店', 'medical'], ['体检', '体检', 'medical'],
    ['电影', '电影', 'fun'], ['电影票', '电影票', 'fun'], ['KTV', 'KTV', 'fun'], ['游戏', '游戏', 'fun'],
    ['健身', '健身', 'sports'], ['游泳', '游泳', 'sports'], ['球场', '球场', 'sports'],
    ['酒店', '酒店', 'travel'], ['民宿', '民宿', 'travel'], ['景点', '景点', 'travel'],
    ['书店', '书店', 'edu'], ['课程', '课程', 'edu'], ['学费', '学费', 'edu'], ['培训', '培训', 'edu'],
    ['宠物', '宠物', 'pet'], ['猫粮', '猫粮', 'pet'], ['狗粮', '狗粮', 'pet'],
    ['理发', '理发', 'other'], ['快递', '快递', 'other'], ['顺丰', '顺丰', 'other'],
  ];

  static const Map<String, String> _catNameHints = {
    'food': '餐饮', 'transport': '交通', 'shopping': '购物', 'fun': '娱乐',
    'comm': '通讯', 'medical': '医疗', 'house': '住房', 'salary': '工资',
    'refund': '退款', 'edu': '教育', 'pet': '宠物', 'sports': '运动',
    'travel': '旅行', 'other': '其他',
  };

  static const Map<String, String> _catAliases = {
    'food': '餐饮', 'transport': '交通', 'shopping': '购物', 'fun': '娱乐',
    'comm': '通讯', 'medical': '医疗', 'house': '住房', 'salary': '工资',
    'refund': '退款', 'edu': '教育', 'pet': '宠物', 'sports': '运动',
    'travel': '旅行', 'other': '其他',
  };

  /// 把猜出的分类 id（如 food / transport）解析成账本里真实存在的分类 id。
  static String resolveCategoryId(Store store, String guessId, {String type = 'expense'}) {
    final all = store.state.categories;
    if (all.isEmpty) return '';
    final sameType = all
        .where((c) =>
            c.type == type && (c.parentId == null || c.parentId!.isEmpty))
        .toList();
    final pool = sameType.isNotEmpty
        ? sameType
        : all.where((c) => c.parentId == null || c.parentId!.isEmpty).toList();
    final target = pool.isNotEmpty ? pool : all;
    for (final c in all) {
      if (c.id == guessId && c.type == type) return c.id;
    }
    final hint = _catNameHints[guessId];
    if (hint != null) {
      for (final c in target) {
        if (c.name.contains(hint)) return c.id;
      }
    }
    final alias = _catAliases[guessId];
    if (alias != null) {
      for (final c in target) {
        if (c.name.contains(alias)) return c.id;
      }
    }
    for (final c in target) {
      if (c.id == 'other' || c.name.contains('其他') || c.name.contains('其它')) {
        return c.id;
      }
    }
    return target.isEmpty ? '' : target.first.id;
  }

  static String _normalize(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0xFF10 && rune <= 0xFF19) {
        buf.writeCharCode(0x30 + (rune - 0xFF10));
      } else if (rune == 0xFF0E) {
        buf.write('.');
      } else if (rune == 0x3002) {
        // 中文句号不当作小数点
        buf.write('。');
      } else {
        buf.writeCharCode(rune);
      }
    }
    return buf
        .toString()
        .replaceAll('，', ',')
        .replaceAll('：', ':')
        .replaceAll('；', ';')
        .replaceAll('￥', '¥')
        .trim();
  }

  static int _applyMultiplier(String number, String? unit) {
    final n = double.tryParse(number.replaceAll(',', '')) ?? 0;
    var v = n;
    final u = (unit ?? '').toLowerCase();
    if (u == '万' || u == 'w') v = n * 10000;
    if (u == '千' || u == 'k') v = n * 1000;
    return Money.fromYuan(v).cents;
  }

  /// 从文本里抽取日期（今天 / 昨天 / 前天 / yyyy-MM-dd / M月D日 等），返回
  /// (日期, 是否显式出现)。不修改文本。
  static (String, bool) extractDate(String text, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    String fmt(DateTime d) => dateKey(d);
    if (text.contains('大前天')) {
      return (fmt(DateTime(today.year, today.month, today.day - 3)), true);
    }
    if (text.contains('前天')) {
      return (fmt(DateTime(today.year, today.month, today.day - 2)), true);
    }
    if (text.contains('昨天') || text.contains('昨日')) {
      return (fmt(DateTime(today.year, today.month, today.day - 1)), true);
    }
    if (text.contains('今天') || text.contains('今日') || text.contains('刚才')) {
      return (fmt(today), true);
    }
    final full = RegExp(r'(\d{4})\s*[-/年]\s*(\d{1,2})\s*[-/月]\s*(\d{1,2})\s*[日号]?')
        .firstMatch(text);
    if (full != null) {
      final y = int.parse(full.group(1)!);
      final m = int.parse(full.group(2)!);
      final d = int.parse(full.group(3)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        final dt = DateTime(y, m, d);
        return (fmt(dt), true);
      }
    }
    final md = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]').firstMatch(text);
    if (md != null) {
      final m = int.parse(md.group(1)!);
      final d = int.parse(md.group(2)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        var dt = DateTime(today.year, m, d);
        if (dt.isAfter(today.add(const Duration(days: 1)))) {
          dt = DateTime(today.year - 1, m, d);
        }
        return (fmt(dt), true);
      }
    }
    final slash = RegExp(r'(?<![\d.])(\d{1,2})/(\d{1,2})(?![\d.])').firstMatch(text);
    if (slash != null) {
      final m = int.parse(slash.group(1)!);
      final d = int.parse(slash.group(2)!);
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        var dt = DateTime(today.year, m, d);
        if (dt.isAfter(today.add(const Duration(days: 1)))) {
          dt = DateTime(today.year - 1, m, d);
        }
        return (fmt(dt), true);
      }
    }
    return (fmt(today), false);
  }

  static String _stripDates(String text) {
    var t = text;
    t = t.replaceAll(
        RegExp(r'\d{4}\s*[-/年]\s*\d{1,2}\s*[-/月]\s*\d{1,2}\s*[日号]?'), ' ');
    t = t.replaceAll(RegExp(r'\d{1,2}\s*月\s*\d{1,2}\s*[日号]'), ' ');
    t = t.replaceAll(RegExp(r'(?<![\d.])\d{1,2}/\d{1,2}(?![\d.])'), ' ');
    return t;
  }

  /// 抽取金额（返回分；未找到返回 0）。
  static int extractAmountCents(String text) {
    final t = _stripDates(text);
    final patterns = <RegExp>[
      RegExp(r'(?:¥|\$|RMB|CNY)\s*(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s*(万|千|w|k)?',
          caseSensitive: false),
      RegExp(r'(\d+(?:,\d{3})*(?:\.\d{1,2})?)\s*(万|千|w|k)?\s*(?:块钱|块|元|圆|rmb|cny)',
          caseSensitive: false),
      // 「35块5」这类口语
      RegExp(r'(\d+)\s*块\s*(\d)\s*(?:毛|角)?'),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(t);
      if (m == null) continue;
      if (identical(p, patterns[2])) {
        final y = int.tryParse(m.group(1)!) ?? 0;
        final j = int.tryParse(m.group(2)!) ?? 0;
        return y * 100 + j * 10;
      }
      return _applyMultiplier(m.group(1)!, m.group(2));
    }
    // 兜底：文本里第一个独立数字（1~2 位小数；避免把「3个」这类数量当金额时
    // 优先带小数的数字）
    final withDecimal =
        RegExp(r'(?<![\d.])(\d+\.\d{1,2})(?![\d.])').firstMatch(t);
    if (withDecimal != null) {
      return _applyMultiplier(withDecimal.group(1)!, null);
    }
    final plain = RegExp(r'(?<![\d.])(\d{1,7})(?![\d.])').firstMatch(t);
    if (plain != null) {
      return _applyMultiplier(plain.group(1)!, null);
    }
    return 0;
  }

  static String _detectType(String text, {String? forcedType}) {
    if (forcedType == 'expense' || forcedType == 'income') return forcedType!;
    for (final w in _incomeWords) {
      if (text.contains(w)) return 'income';
    }
    for (final w in _expenseWords) {
      if (text.contains(w)) return 'expense';
    }
    return 'expense';
  }

  static (String, String)? _detectMerchant(String text) {
    for (final m in _merchants) {
      if (text.contains(m[0])) return (m[1], m[2]);
    }
    return null;
  }

  static String _cleanNote(String text) {
    var t = _stripDates(text);
    t = t.replaceAll(RegExp(r'(?:¥|\$|RMB|CNY)\s*\d+(?:,\d{3})*(?:\.\d{1,2})?\s*(万|千|w|k)?',
        caseSensitive: false), ' ');
    t = t.replaceAll(
        RegExp(r'\d+(?:,\d{3})*(?:\.\d{1,2})?\s*(万|千|w|k)?\s*(?:块钱|块|元|圆|rmb|cny)?',
            caseSensitive: false),
        ' ');
    for (final w in [..._incomeWords, ..._expenseWords]) {
      t = t.replaceAll(w, ' ');
    }
    t = t.replaceAll(RegExp(r'[，,。：:;；!！?？~、\s]+'), ' ').trim();
    return t;
  }

  /// 自然语言记账解析入口。
  static BookkeepingDraft parseText(
    Store store,
    String input, {
    DateTime? now,
    String? forcedType,
  }) {
    final raw = input.trim();
    final text = _normalize(raw);
    final type = _detectType(text, forcedType: forcedType);
    final amountCents = extractAmountCents(text);
    final (date, dateExplicit) = extractDate(text, now: now);
    final merchantHit = _detectMerchant(text);
    final merchant = merchantHit?.$1 ?? '';
    final guessCat = merchantHit?.$2 ?? CsvBills.guessCategory('${merchantHit?.$1 ?? ''} $text');
    final catId = resolveCategoryId(store, guessCat, type: type);
    final noteCleaned = _cleanNote(text);
    final note = merchant.isNotEmpty
        ? (noteCleaned.isEmpty ? merchant : noteCleaned)
        : (noteCleaned.isEmpty ? raw : noteCleaned);

    final categoryMatched = _catAliases.containsKey(guessCat);
    var confidence = 0.35;
    if (amountCents > 0) confidence += 0.3;
    if (dateExplicit) confidence += 0.15;
    if (merchantHit != null) confidence += 0.1;
    if (categoryMatched) confidence += 0.1;
    if (confidence > 1) confidence = 1;

    return BookkeepingDraft(
      type: type,
      amountCents: amountCents,
      currency: store.baseCurrency(),
      date: date,
      merchant: merchant,
      note: note,
      catId: catId,
      confidence: double.parse(confidence.toStringAsFixed(2)),
      raw: raw,
      amountFound: amountCents > 0,
    );
  }

  /// 小票 / 发票文字解析（OCR 文字由外部提供或用户粘贴）。
  static BookkeepingDraft parseReceiptText(
    Store store,
    String receiptText, {
    DateTime? now,
  }) {
    final raw = receiptText.trim();
    final lines = raw
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final (date, _) = extractDate(raw, now: now);

    // 商户：优先含门店关键词的行，其次第一个非纯数字行
    String merchant = '';
    const shopHints = ['店', '超市', '餐厅', '公司', '商场', '酒楼', '食府', '咖啡', '便利', '药房', '酒店', '中心'];
    for (final l in lines.take(4)) {
      if (RegExp(r'^[\d\s:.\-/¥$]+$').hasMatch(l)) continue;
      if (l.contains('发票') || l.contains('小票') || l.contains('收据')) continue;
      if (RegExp(r'^[\u4e00-\u9fffA-Za-z0-9（）()·\-]{2,30}$').hasMatch(l)) {
        merchant = l;
        break;
      }
    }
    if (merchant.isEmpty) {
      for (final l in lines.take(4)) {
        for (final h in shopHints) {
          if (l.contains(h)) {
            merchant = l;
            break;
          }
        }
        if (merchant.isNotEmpty) break;
      }
    }

    // 金额：合计 / 实付 / 应付 优先，其次全文最大金额
    var amountCents = 0;
    const totalKeys = ['实付', '实收', '应付', '合计', '总计', '总金额', '合计金额', '小计'];
    for (final key in totalKeys) {
      for (final l in lines.reversed) {
        if (!l.contains(key)) continue;
        final c = extractAmountCents(l.replaceAll(key, ' '));
        if (c > 0) {
          amountCents = c;
          break;
        }
      }
      if (amountCents > 0) break;
    }
    if (amountCents <= 0) {
      for (final l in lines) {
        final c = extractAmountCents(l);
        if (c > amountCents) amountCents = c;
      }
    }

    // 品项：形如 "拿铁 28.00" 的行
    final items = <String>[];
    for (final l in lines) {
      final m = RegExp(r'^(.{1,18}?)\s+[\d]+\.\d{1,2}\s*$').firstMatch(l);
      if (m == null) continue;
      final name = m.group(1)!.trim();
      if (name.isEmpty || totalKeys.any(name.contains)) continue;
      if (RegExp(r'^[\d\s.:/\-]+$').hasMatch(name)) continue;
      items.add(name);
    }

    final guess = CsvBills.guessCategory('$merchant $raw');
    final catId = resolveCategoryId(store, guess, type: 'expense');
    var note = merchant;
    if (items.isNotEmpty) {
      final head = items.take(3).join('、');
      note = merchant.isEmpty ? head : '$merchant · $head';
    }
    if (note.isEmpty) note = raw.length > 24 ? raw.substring(0, 24) : raw;

    var confidence = 0.3;
    if (amountCents > 0) confidence += 0.3;
    if (merchant.isNotEmpty) confidence += 0.2;
    if (items.isNotEmpty) confidence += 0.1;
    if (guess != 'other') confidence += 0.1;

    return BookkeepingDraft(
      type: 'expense',
      amountCents: amountCents,
      currency: store.baseCurrency(),
      date: date,
      merchant: merchant,
      note: note,
      catId: catId,
      confidence: confidence > 1 ? 1 : double.parse(confidence.toStringAsFixed(2)),
      raw: raw,
      amountFound: amountCents > 0,
    );
  }

  /// 重复记账候选：同收支类型、金额相同（±0.01）、日期相差 ≤ 1 天。
  static List<DuplicateCandidate> findDuplicates(
    Store store,
    BookkeepingDraft draft,
  ) {
    if (draft.amountCents <= 0) return const [];
    final draftDay = DateTime.tryParse(draft.date) ?? DateTime.now();
    final amountYuan = draft.amountCents / 100.0;
    final out = <DuplicateCandidate>[];
    for (final r in store.records) {
      if (r.type != draft.type) continue;
      final rDay = DateTime.tryParse(
          r.date.length >= 10 ? r.date.substring(0, 10) : r.date);
      if (rDay == null) continue;
      final diff = rDay.difference(draftDay).inDays.abs();
      if (diff > 1) continue;
      final amt = store.baseOf(r);
      if ((amt - amountYuan).abs() > 0.01) continue;
      out.add(DuplicateCandidate(
        recordId: r.id,
        note: r.note.isEmpty ? FinanceStatsCategory.fallback(store, r.catId) : r.note,
        amount: amt,
        date: r.date.length >= 10 ? r.date.substring(0, 10) : r.date,
        reason: diff == 0 ? '同一天、同金额' : '相差 1 天内、同金额',
      ));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out.take(5).toList();
  }
}

class FinanceStatsCategory {
  static String fallback(Store store, String catId) =>
      store.state.categoryById[catId]?.name ?? '未分类';
}

/// 外部能力依赖说明（界面用于明确告知未完成原因，不以假数据替代）。
class SmartBookkeepingDependencies {
  SmartBookkeepingDependencies._();

  static const String ocrStatus = '未集成';
  static const String ocrReason =
      '拍照识别小票 / 发票需要接入 OCR SDK 或云端票据识别 API（含密钥与隐私合规评估），'
      '当前版本未集成；可先手动粘贴小票文字，由本地解析引擎识别金额、商户与品项。';

  static const String voiceStatus = '未集成';
  static const String voiceReason =
      '语音记账依赖系统语音识别插件与麦克风权限（原生侧集成），当前版本未集成语音转文字；'
      '识别出的文字可直接复用本页的自然语言解析能力。';
}