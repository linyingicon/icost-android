import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;

import 'package:youshu_app/core/backup/backup_cipher.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 后台生成脱敏后的导出文本：深拷贝 + 去凭据 + 缩进编码一次做完，
/// 跨设备导出时全程不占用主线程。
String _buildExportText(Map<String, dynamic> raw) {
  final safe = jsonDecode(jsonEncode(raw)) as Map<String, dynamic>;
  final settings = safe['settings'];
  if (settings is Map) {
    settings['pin'] = '';
    settings['password'] = false;
    settings['faceId'] = false;
    settings['backupPass'] = '';
    final cb = settings['cloudbase'];
    if (cb is Map) {
      cb['password'] = '';
      cb['loggedIn'] = false;
    }
    final wd = settings['webdav'];
    if (wd is Map) {
      wd['pass'] = '';
    }
  }
  return const JsonEncoder.withIndent('  ').convert(safe);
}

/// 后台解析备份文本：返回 null 表示不是有效备份。
IcostState? _parseBackupText(String text) {
  try {
    final data = jsonDecode(text);
    if (data is! Map || data['records'] is! List) return null;
    return IcostState.fromJson(data.map((k, v) => MapEntry('$k', v)));
  } catch (_) {
    return null;
  }
}

String sealBackupTextInBackground(Map<String, dynamic> args) =>
    BackupCipher.seal(args['plain'] as String, args['password'] as String);

String? openBackupTextInBackground(Map<String, dynamic> args) =>
    BackupCipher.open(args['text'] as String, args['password'] as String);

/// 后台加密备份（PBKDF2 + gzip + AES-GCM）；大账本不占主线程，失败直接抛出。
Future<String> sealBackupTextAsync(String plain, String password) async {
  try {
    return await compute(sealBackupTextInBackground, <String, dynamic>{
      'plain': plain,
      'password': password
    }).timeout(const Duration(seconds: 60));
  } catch (e) {
    throw StateError('备份加密失败：$e');
  }
}

/// 后台解密备份；密码错误/损坏返回 null（禁止回退主线程解密）。
Future<String?> openBackupTextAsync(String text, String password) async {
  try {
    return await compute(openBackupTextInBackground, <String, dynamic>{
      'text': text,
      'password': password
    }).timeout(const Duration(seconds: 60));
  } catch (_) {
    return null;
  }
}

/// 导入 / 导出：与 Web 端 Store.exportJSON / exportCSV 同构
class Exporter {
  /// 导出文本：跨设备恢复用，去掉本机解锁凭据与云同步账号密码。
  /// 备份会上传到 CloudBase / WebDAV 并经剪贴板传播，凭据不得随包外泄；
  /// 恢复后由用户在同步页重新登录填写即可。
  /// 是否为密码加密备份（YSBK1:）。
  static bool isEncryptedBackup(String text) => BackupCipher.isEncrypted(text);

  /// 解析明文或密码加密备份；加密备份用 [password] 解密后再解析。
  /// 大文件解析/解密都在后台 isolate 完成；失败返回 null。
  static Future<IcostState?> decodeAsync(String text,
      {String password = ''}) async {
    var body = text;
    if (BackupCipher.isEncrypted(body)) {
      if (password.isEmpty) return null;
      final plain = await openBackupTextAsync(body, password);
      if (plain == null) return null;
      body = plain;
    }
    return parseAsync(body);
  }

  static String json(IcostState state) {
    final safe = jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>;
    final settings = safe['settings'];
    if (settings is Map) {
      settings['pin'] = '';
      settings['password'] = false;
      settings['faceId'] = false;
      // 备份加密密码只存本机，不随备份包外泄
      settings['backupPass'] = '';
      // 云同步凭据：只清密码/令牌，保留 env、url、user、autoSync 等非敏感配置
      final cb = settings['cloudbase'];
      if (cb is Map) {
        cb['password'] = '';
        cb['loggedIn'] = false;
      }
      final wd = settings['webdav'];
      if (wd is Map) {
        wd['pass'] = '';
      }
    }
    return const JsonEncoder.withIndent('  ').convert(safe);
  }

  /// 与 [json] 等价，但把深拷贝 + 去凭据 + 缩进编码全部放到后台 isolate，
  /// 供 WebDAV / 云同步上传等大文件场景使用，避免卡主线程。
  static Future<String> jsonAsync(IcostState state) async {
    final raw = state.toJson();
    // P0-02：后台编码失败/超时直接抛出，绝不退回主线程同步编码大账本。
    return compute(_buildExportText, raw);
  }

  static String backupName(DateTime now) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '有数备份_${now.year}-${p(now.month)}-${p(now.day)}_${p(now.hour)}${p(now.minute)}.json';
  }

  /// 账单导出表格行（CSV 与 Excel 共用同一套列与顺序）。
  static List<List<String>> csvRows(Store store) {
    final base = store.baseCurrency();
    final symbolName = '折合${_symbol(base)}';
    final rows = <List<String>>[
      ['日期', '类型', '分类', '金额', '币种', symbolName, '账户', '备注', '账本'],
    ];
    final recs = store.currentLedgerRecords().toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    for (final r in recs) {
      final type =
          r.type == 'expense' ? '支出' : (r.type == 'income' ? '收入' : '转账');
      rows.add([
        r.date.replaceFirst('T', ' '),
        type,
        store.category(r.catId)?.name ?? '',
        r.amount.toDouble().toStringAsFixed(2),
        r.currency.isEmpty ? base : r.currency,
        store.baseOf(r).toStringAsFixed(2),
        store.account(r.accountId)?.name ?? '',
        r.note,
        r.raw['ledger'] == null ? store.state.ledger : '${r.raw['ledger']}',
      ]);
    }
    return rows;
  }

  /// CSV：BOM + 全字段引号 + CRLF，Excel 直接打开不乱码
  static String csv(Store store) {
    final rows = csvRows(store);
    final body = rows
        .map((row) => row.map((c) => '"${c.replaceAll('"', '""')}"').join(','))
        .join('\r\n');
    return '\uFEFF$body';
  }

  static String _symbol(String code) {
    const map = {
      'CNY': '¥',
      'USD': '\$',
      'HKD': 'HK\$',
      'EUR': '€',
      'JPY': 'JP¥',
      'GBP': '£',
      'KRW': '₩',
      'TWD': 'NT\$',
      'SGD': 'S\$',
      'AUD': 'A\$',
      'CAD': 'C\$',
      'THB': '฿',
    };
    return map[code] ?? '';
  }

  static String csvName(Store store, DateTime now) {
    final recs = store.currentLedgerRecords();
    final dates = recs
        .map((r) => r.date.length >= 7 ? r.date.substring(0, 7) : '')
        .where((d) => d.isNotEmpty)
        .toList()
      ..sort();
    final range = dates.isEmpty
        ? '${now.year}-${now.month.toString().padLeft(2, '0')}'
        : '${dates.first}-${dates.last}';
    final ledger = store.state.ledger.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return '有数账单_${ledger}_$range.csv';
  }

  /// 解析并校验：返回 null 表示不是有效备份
  static IcostState? parse(String text) => _parseBackupText(text);

  /// 与 [parse] 等价，但把大文件 jsonDecode + fromJson 放到后台 isolate，
  /// 供 WebDAV / 云同步恢复使用，避免恢复时卡主线程。
  static Future<IcostState?> parseAsync(String text) async {
    // P0-02：后台解析失败直接返回 null，禁止回退主线程解析大备份。
    try {
      return await compute(_parseBackupText, text);
    } catch (_) {
      return null;
    }
  }

  /// 跨设备合并两份状态。返回 (新增账单数, 跳过重复数, 合并后的 map)。
  ///
  /// 语义是「本机为主、追加新数据」：账单按 id + 内容指纹去重后追加，
  /// 集合类数据按 id 去重追加，本机已有的配置一律保留。
  ///
  /// 指纹带完整时间戳与类型：只用「日期+金额+备注」会把同一天记的两笔
  /// 「午餐 15」误判成重复，静默吞掉用户真实数据。
  static (int, int, Map<String, dynamic>) merge(
    Map<String, dynamic> current,
    Map<String, dynamic> incoming,
  ) {
    final merged = Map<String, dynamic>.from(current);
    final curRecords =
        (current['records'] as List? ?? const []).cast<Map<String, dynamic>>();
    final ids = <String>{for (final r in curRecords) '${r['id']}'};
    String fp(Map<String, dynamic> r) {
      final amount = r['amount'] is num
          ? (r['amount'] as num).toStringAsFixed(2)
          : '${r['amount']}';
      return '${r['date'] ?? ''}|${r['type'] ?? ''}|$amount|${r['note'] ?? ''}';
    }

    // 指纹 → 本机记录 id：另一台设备的从属账单 / AA 主单指向被判重跳过的
    // 记录时，要重映射到本机同内容的那条，否则合并后引用悬空。
    final localByFp = <String, String>{};
    for (final r in curRecords) {
      localByFp.putIfAbsent(fp(r), () => '${r['id']}');
    }
    final incomingToLocal = <String, String>{};
    // 深拷贝本机记录：后面的 fixRef 可能删改元素字段，不能让用户在确认合并
    // 之前就修改到当前 state 里的同一批 Map。
    final newRecords =
        curRecords.map((r) => Map<String, dynamic>.from(r)).toList();
    var added = 0;
    var skipped = 0;
    for (final raw in (incoming['records'] as List? ?? const [])) {
      if (raw is! Map<String, dynamic>) continue;
      final id = '${raw['id']}';
      if (ids.contains(id)) {
        skipped++;
        continue;
      }
      final localHit = localByFp[fp(raw)];
      if (localHit != null) {
        incomingToLocal[id] = localHit;
        skipped++;
        continue;
      }
      newRecords.add(Map<String, dynamic>.from(raw));
      ids.add(id);
      localByFp.putIfAbsent(fp(raw), () => id);
      added++;
    }

    // 悬空引用兜底：从属账单指向的主单既不在本机也不在新增里时，
    // 摘掉标记让它退化成普通账单（金额、统计字段保持原样）。
    String fixRef(String owner) {
      if (owner.isEmpty) return owner;
      if (ids.contains(owner)) return owner;
      return incomingToLocal[owner] ?? '';
    }

    for (final r in newRecords) {
      for (final key in ['companionOf', 'linkId', 'rcCreditOf']) {
        final v = '${r[key] ?? ''}';
        if (v.isEmpty) continue;
        final fixed = fixRef(v);
        if (fixed.isEmpty) {
          r.remove(key);
        } else if (fixed != v) {
          r[key] = fixed;
        }
      }
    }
    merged['records'] = newRecords;

    // 集合类字段：按 id 合并
    for (final key in [
      'accounts',
      'categories',
      'tags',
      'ledgers',
      'templates',
      'combos',
      'periodic',
      'periodicBills',
      'savingPlans',
      // AA 分摊分组是顶层 list：漏合会让合并进来的 AA 账单在 AA 页消失，
      // 删账单时也找不到分组做级联清理。
      'aaBills',
      // 权益券包与转卖流水：漏合会导致券包与账单引用一起悬空。
      'benefits',
      'benefitSales',
    ]) {
      final curList =
          (current[key] as List? ?? const []).cast<Map<String, dynamic>>();
      final keyIds = <String>{for (final e in curList) '${e['id']}'};
      final out = List<Map<String, dynamic>>.from(curList);
      for (final raw in (incoming[key] as List? ?? const [])) {
        if (raw is! Map<String, dynamic>) continue;
        if (keyIds.contains('${raw['id']}')) continue;
        out.add(Map<String, dynamic>.from(raw));
        keyIds.add('${raw['id']}');
      }
      merged[key] = out;
    }

    // 分类预算按 catId 合并（本机优先，只补本机没有的），月度总预算保留本机：
    // 两台设备各自设的预算不该被对方覆盖。
    final catBudget = current['categoryBudget'];
    if (catBudget is Map) {
      final cb = Map<String, dynamic>.from(catBudget);
      final incomingCb = incoming['categoryBudget'];
      if (incomingCb is Map) {
        incomingCb.forEach((k, v) {
          cb.putIfAbsent('$k', () => v);
        });
      }
      merged['categoryBudget'] = cb;
    }
    return (added, skipped, merged);
  }
}
