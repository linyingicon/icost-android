import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/database/database_manager.dart';

/// 启动看门狗失效的真实原因回归：旧实现在 loadAsync 里同步遍历 .daily 目录，
/// 逐个 readAsStringSync + AES 解密 + jsonDecode，快照一多就堵死主线程事件循环，
/// 看门狗 Timer 与「跳过加载」按钮都排不上队。修复后这些解密全部在后台隔离里
/// 完成。这里直接验证后台扫描纯函数：多份加密快照能正确解密、统计、按 id 去重，
/// 明文可供恢复，且不会误判损坏数据。
void main() {
  late DataCipher cipher;
  final key = base64Encode(List<int>.generate(32, (i) => i + 7));

  setUp(() => cipher = DataCipher.fromKeyString(key));

  String sealedState(int records) {
    final st = IcostState.fromJson(<String, dynamic>{
      'records': <dynamic>[
        for (var i = 0; i < records; i++)
          <String, dynamic>{
            'id': 'r$i',
            'type': 'expense',
            'amount': i + 1,
            'date': '2026-01-01',
          },
      ],
    });
    return cipher.seal(jsonEncode(st.toJson()));
  }

  Map<String, dynamic> scan({
    required List<Map<String, dynamic>> rows,
    List<Map<String, dynamic>> legacyItems = const [],
    String? legacyBackup,
  }) =>
      scanBackupMetaInBackground(<String, dynamic>{
        'key': key,
        'rows': rows,
        'legacyItems': legacyItems,
        'legacyBackup': legacyBackup,
      });

  test('多份加密 SQLite 快照被正确解密统计，最新一份作为备份', () {
    final scanned = scan(
      rows: [
        <String, dynamic>{
          'id': '2026-01-03',
          'payload': sealedState(9),
          'record_count': 9,
        },
        <String, dynamic>{
          'id': '2026-01-02',
          'payload': sealedState(6),
          'record_count': 6,
        },
      ],
    );
    final snaps = scanned['snapshots'] as List;
    expect(snaps.length, 2);
    expect((snaps.first['text'] as String).isNotEmpty, isTrue,
        reason: '快照明文应被解密出来供恢复');
    expect(scanned['backupCount'], 9, reason: '最新快照作为当前备份');
    expect(jsonDecode(scanned['backupText'] as String)['records'].length, 9);
  });

  test('遗留 .daily 快照与 SQLite 快照按 id 去重后合并', () {
    final dupe = sealedState(4);
    final scanned = scan(
      rows: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': '2026-01-01',
          'payload': dupe,
          'record_count': 4,
        },
      ],
      legacyItems: [
        <String, dynamic>{'id': '2026-01-01', 'sealed': dupe}, // 重复 id
        <String, dynamic>{'id': '2026-01-02', 'sealed': sealedState(5)},
      ],
    );
    final snaps = scanned['snapshots'] as List;
    expect(snaps.length, 2, reason: '重复 id 只保留一份');
    expect(snaps.map((e) => e['id']).toSet().length, 2);
    expect(snaps.any((e) => e['count'] == 5), isTrue);
  });

  test('损坏 / 错误密钥的密文不会抛错，只跳过该份', () {
    final scanned = scan(
      rows: <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'bad',
          'payload': 'YSC1:not-valid-base64',
          'record_count': 0,
        },
      ],
      legacyBackup: 'YSC1:broken',
    );
    final snaps = scanned['snapshots'] as List;
    expect(snaps.length, 1);
    expect(snaps.first['text'], '');
    expect(scanned['backupText'], isNull);
  });
}
