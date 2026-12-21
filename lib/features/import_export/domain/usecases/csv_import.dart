/// CSV 账单解析：识别微信 / 支付宝 / 通用格式，输出可预览、可映射的账单行。
///
/// 纯 Dart 实现，不引入第三方依赖。用户以「粘贴文本」方式导入，
/// 文本编辑器打开 GBK 编码的微信账单后复制，粘贴过来即为 UTF-8，天然规避编码问题。
library;

class CsvBill {
  final String date; // ISO: yyyy-MM-ddTHH:mm
  final String type; // expense / income
  final double amount;
  final String currency;
  final String note;
  final String rawType;
  final String categoryHint; // 原始分类文本（若有）
  final String accountHint; // 原始账户 / 支付方式文本（若有）
  bool selected;
  bool duplicate;

  CsvBill({
    required this.date,
    required this.type,
    required this.amount,
    required this.currency,
    required this.note,
    required this.rawType,
    this.categoryHint = '',
    this.accountHint = '',
    this.selected = true,
    this.duplicate = false,
  });

  Map<String, dynamic> toMap() => {
        'date': date,
        'type': type,
        'amount': amount,
        'currency': currency,
        'note': note,
        'rawType': rawType,
        'categoryHint': categoryHint,
        'accountHint': accountHint,
      };
}

class CsvParseResult {
  final List<String> headers;
  final List<List<String>> rawRows;
  final List<CsvBill> bills;
  final String format; // 微信 / 支付宝 / 银行 / 通用
  final Map<String, int> mapping;

  /// 被跳过的数据行及原因（空行 / 金额无效），用于导入前的错误报告。
  final List<({int row, String reason})> skipped;

  CsvParseResult({
    required this.headers,
    required this.rawRows,
    required this.bills,
    required this.format,
    required this.mapping,
    this.skipped = const [],
  });

  bool get isEmpty => bills.isEmpty;
}

/// 字段键：与 guessMapping 返回的列索引对应。
const csvFields = <String>[
  'date',
  'type',
  'amount',
  'note',
  'account',
  'category',
];

const csvFieldLabels = <String, String>{
  'date': '交易日期',
  'type': '收支类型',
  'amount': '金额',
  'note': '备注 / 商品',
  'account': '账户 / 支付方式',
  'category': '分类（可选）',
};

class CsvBills {
  /// 拆分 CSV 文本为二维表格，支持引号包裹、字段内逗号与换行。
  static List<List<String>> split(String text) {
    // 去 BOM
    if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
      text = text.substring(1);
    }
    // 推断分隔符：优先按首行中逗号 / 制表符 / 分号数量
    final firstLine = text.split(RegExp(r'\r?\n')).first;
    String delim = ',';
    int maxCount = 0;
    for (final d in [',', '\t', ';']) {
      final c = firstLine.split(d).length - 1;
      if (c > maxCount) {
        maxCount = c;
        delim = d;
      }
    }

    final rows = <List<String>>[];
    final row = <String>[];
    final buf = StringBuffer();
    bool quoted = false;

    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '"') {
        if (quoted && i + 1 < text.length && text[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (ch == delim && !quoted) {
        row.add(buf.toString().trim());
        buf.clear();
      } else if ((ch == '\n' || ch == '\r') && !quoted) {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(buf.toString().trim());
        buf.clear();
        if (row.any((c) => c.isNotEmpty)) rows.add(List<String>.from(row));
        row.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty || row.isNotEmpty) {
      row.add(buf.toString().trim());
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
    }
    return rows;
  }

  /// 识别账单来源格式。
  static String detectFormat(List<String> headers) {
    final joined = headers.join(' ');
    // 支付宝强特征优先（「收/支」是两者共有列，不能先判微信）
    if (joined.contains('交易创建时间') ||
        joined.contains('交易号') ||
        joined.contains('商家订单号')) {
      return '支付宝';
    }
    if (joined.contains('交易时间') ||
        joined.contains('当前状态') ||
        joined.contains('支付方式')) {
      return '微信支付';
    }
    if (joined.contains('交易日期') ||
        joined.contains('摘要') ||
        (joined.contains('借方') && joined.contains('贷方'))) {
      return '银行流水';
    }
    return '通用 CSV';
  }

  /// 根据表头猜测字段映射。
  static Map<String, int> guessMapping(List<String> headers) {
    // 按「关键字优先级」遍历：先找第一个关键字匹配的所有列，再找第二个……
    // 这样「商品名称」总能抢在「交易对方」前面，不受列顺序影响。
    int find(List<String> kws) {
      for (final kw in kws) {
        for (int i = 0; i < headers.length; i++) {
          if (headers[i].contains(kw)) return i;
        }
      }
      return -1;
    }

    return {
      'date': find(['交易时间', '交易创建时间', '交易日期', '日期', 'date', 'time', '付款时间']),
      // 「收/支」优先于「类型」：微信的「交易类型」列是商户消费/转账，真正的收支在「收/支」列
      'type': find(['收/支', '收支', '收入/支出', '借贷', 'type', '类型']),
      'amount': find(['金额(元)', '金额（元）', '金额', '发生额', '交易金额', 'amount']),
      // 「商品」优先于「交易对方」：账单描述通常更有意义
      'note':
          find(['商品名称', '商品', '摘要', '备注', '说明', 'note', '交易对方', '商户', '对方']),
      'account': find(['支付方式', '账户', '卡号', '资金渠道', 'account']),
      'category': find(['分类', '类别', 'category', '收支类型']),
    };
  }

  /// 解析金额：去掉货币符号、千分位、正负号，仅取数值。
  static double parseAmount(String s) {
    final cleaned = s.replaceAll(RegExp(r'[¥￥$€£,\s]'), '');
    final v = double.tryParse(cleaned.replaceAll(RegExp(r'[^0-9.\-]'), ''));
    if (v == null) return 0;
    return v.abs();
  }

  /// 推断币种。
  static String parseCurrency(String amountText, String note) {
    if (amountText.contains(r'$') ||
        note.contains('美元') ||
        note.contains('USD')) return 'USD';
    if (amountText.contains('HK\$') ||
        note.contains('港币') ||
        note.contains('HKD')) return 'HKD';
    if (amountText.contains('€')) return 'EUR';
    if (amountText.contains('£')) return 'GBP';
    if (amountText.contains('¥') || note.contains('人民币')) return 'CNY';
    return 'CNY';
  }

  /// 推断收支类型：优先看明确的收/支列，其次看金额符号。
  static String parseType(String rawType, String amountText) {
    final t = rawType.trim();
    if (t.contains('收入') ||
        t.contains('转入') ||
        t.contains('收款') ||
        t.contains('入账') ||
        t.toUpperCase() == 'INCOME' ||
        t == '贷' ||
        t == '收') {
      return 'income';
    }
    if (t.contains('支出') ||
        t.contains('转出') ||
        t.contains('付款') ||
        t.contains('消费') ||
        t.toUpperCase() == 'EXPENSE' ||
        t == '借' ||
        t == '支') {
      return 'expense';
    }
    // 支付宝/微信有时用正负号：负数=支出
    if (amountText.trim().startsWith('-')) return 'expense';
    // "不计收支" 的交易按支出处理
    return 'expense';
  }

  /// 归一化日期为 yyyy-MM-ddTHH:mm。
  static String parseDate(String s) {
    final t = s.trim();
    // 2026-11-26 08:12 / 2026/11/26 08:12 / 2026-11-26T08:12
    var m = RegExp(r'(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})').firstMatch(t);
    String? y, mo, d;
    if (m != null) {
      y = m.group(1);
      mo = m.group(2);
      d = m.group(3);
    } else {
      // 20261126
      m = RegExp(r'(\d{4})(\d{2})(\d{2})').firstMatch(t);
      if (m != null) {
        y = m.group(1);
        mo = m.group(2);
        d = m.group(3);
      }
    }
    if (y == null || mo == null || d == null) {
      final now = DateTime.now();
      return _iso(now);
    }
    // 时间
    String hh = '00', mm = '00';
    final tm = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(t);
    if (tm != null) {
      hh = tm.group(1)!.padLeft(2, '0');
      mm = tm.group(2)!;
    }
    return '$y-${mo.padLeft(2, '0')}-${d.padLeft(2, '0')}T$hh:$mm';
  }

  static String _iso(DateTime dt) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${p(dt.month)}-${p(dt.day)}T${p(dt.hour)}:${p(dt.minute)}';
  }

  /// 基于备注关键词猜测分类 id（使用 App 内置分类 id）。
  static String guessCategory(String note) {
    final n = note.toLowerCase();
    const rules = <List<String>>[
      ['早餐', '午餐', '晚餐', '咖啡', '奶茶', '餐饮', '饭', '外卖', '肯德基', '星巴克', 'food'],
      ['地铁', '公交', '打车', '加油', '停车', '高铁', '机票', '交通', 'transport'],
      ['超市', '购物', '服饰', '数码', '日用', '淘宝', '京东', '拼多多', 'shopping'],
      ['电影', '游戏', '娱乐', 'ktv', 'fun'],
      ['话费', '通讯', '宽带', '流量', 'comm'],
      ['药', '医院', '医疗', '体检', 'medical'],
      ['房租', '物业', '水电', '燃气', 'house'],
      ['工资', '薪资', 'salary'],
      ['退款', 'refund'],
      ['书', '课程', '教育', 'edu'],
      ['宠物', '猫', '狗', 'pet'],
      ['健身', '运动', 'sports'],
      ['旅行', '酒店', '旅游', 'travel'],
    ];
    for (final rule in rules) {
      final cid = rule.last;
      for (int i = 0; i < rule.length - 1; i++) {
        if (n.contains(rule[i])) return cid;
      }
    }
    return 'other';
  }

  /// 内容指纹，用于去重。
  static String fingerprint(CsvBill b) =>
      '${b.date.substring(0, 10)}|${b.amount.toStringAsFixed(2)}|${b.note}';

  /// 主解析入口。
  /// 定位真实表头行：微信 / 支付宝导出常带多行说明，首行往往不是表头。
  /// 页面映射与解析必须共用这一逻辑，否则会拿说明行当表头导致全部字段错位。
  static int headerIndex(List<List<String>> rows) {
    int headerIdx = 0;
    int bestScore = -1;
    for (int i = 0; i < rows.length && i < 12; i++) {
      final joined = rows[i].join(' ');
      int score = 0;
      for (final kw in [
        '日期',
        '时间',
        '金额',
        '收/支',
        '收支',
        '类型',
        '交易',
        '摘要',
        'amount',
        'date'
      ]) {
        if (joined.contains(kw)) score++;
      }
      if (rows[i].length > bestScore && score > 0) {
        bestScore = rows[i].length;
        headerIdx = i;
      }
    }
    return headerIdx;
  }

  static CsvParseResult parse(
    String text, {
    Map<String, int>? mappingOverride,
    List<String>? existingFingerprints,
  }) {
    final rows = split(text);
    if (rows.isEmpty) {
      return CsvParseResult(
        headers: const [],
        rawRows: const [],
        bills: const [],
        format: '通用 CSV',
        mapping: const {},
      );
    }

    // 跳过前置的说明行：找到列数最多且包含可识别字段的行作为表头
    final headerIdx = headerIndex(rows);

    final headers = rows[headerIdx];
    final mapping = mappingOverride ?? guessMapping(headers);
    final dataRows = rows.skip(headerIdx + 1).toList();
    final existing = existingFingerprints?.toSet() ?? <String>{};
    final seen = <String>{};

    final bills = <CsvBill>[];
    final skipped = <({int row, String reason})>[];
    for (var i = 0; i < dataRows.length; i++) {
      final r = dataRows[i];
      String cell(String key) {
        final idx = mapping[key] ?? -1;
        return (idx >= 0 && idx < r.length) ? r[idx].trim() : '';
      }

      final dateRaw = cell('date');
      final amountRaw = cell('amount');
      final amount = parseAmount(amountRaw);
      if (amount <= 0) {
        // 错误报告：区分真正的空行与「有内容但金额解析失败」的行，
        // 此前这类行被静默丢弃，用户只看到「导入 0 笔」却不知原因。
        final rowNo = headerIdx + 1 + i;
        if (r.every((c) => c.trim().isEmpty)) {
          skipped.add((row: rowNo, reason: '空行'));
        } else if (dateRaw.isEmpty && amountRaw.isEmpty) {
          skipped.add((row: rowNo, reason: '缺少日期与金额列'));
        } else {
          skipped.add((row: rowNo, reason: '金额无法解析（"$amountRaw"）'));
        }
        continue;
      }

      final note = cell('note');
      final rawType = cell('type');
      final type = parseType(rawType, amountRaw);
      final bill = CsvBill(
        date: parseDate(dateRaw),
        type: type,
        amount: amount,
        currency: parseCurrency(amountRaw, note),
        note: note,
        rawType: rawType,
        categoryHint: cell('category'),
        accountHint: cell('account'),
      );
      // 去重：同一天 + 同金额 + 同备注；批内重复同样要标记，
      // 否则同一份文件里重复的行会被重复导入。
      final fp = fingerprint(bill);
      bill.duplicate = existing.contains(fp) || seen.contains(fp);
      seen.add(fp);
      bill.selected = !bill.duplicate;
      bills.add(bill);
    }

    return CsvParseResult(
      headers: headers,
      rawRows: dataRows,
      bills: bills,
      format: detectFormat(headers),
      mapping: mapping,
      skipped: skipped,
    );
  }

  /// 生成可复制到剪贴板的示例微信账单（供用户预览导入流程）。
  static String demoWechat() => [
        '交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态',
        '2026-11-26 08:12,商户消费,肯德基,早餐,支出,¥32.50,零钱,支付成功',
        '2026-11-25 15:40,商户消费,星巴克,生椰拿铁,支出,¥18.00,零钱,支付成功',
        '2026-11-24 19:20,商户消费,海底捞,聚餐,支出,¥68.00,银行卡,支付成功',
        '2026-11-23 08:05,交通出行,地铁,乘车码,支出,¥6.00,零钱,支付成功',
        '2026-11-20 21:03,商户消费,Amazon,耳机,支出,\$25.60,PayPal,支付成功',
        '2026-11-10 10:00,转账,公司,11月工资,收入,¥28500.00,银行卡,已存入零钱',
        '2026-11-08 12:00,红包,朋友,份子钱,支出,¥260.00,零钱,支付成功',
      ].join('\r\n');
}
