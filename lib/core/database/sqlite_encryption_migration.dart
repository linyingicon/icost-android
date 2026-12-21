import 'dart:io';

import 'package:sqflite/sqflite.dart';

/// 把历史明文 SQLite 数据库迁移为 SQLCipher 加密数据库（仅在 Android 调用）。
///
/// 安全性约束：
/// - 迁移过程中绝不修改/删除原始明文库；新库先写临时文件，成功后再原子替换，
///   原始明文库重命名为 `*.plain-legacy-<时间戳>` 保留作回退；
/// - 任一步骤失败：关闭并删除临时文件，原库保持原样，下次启动可重试；
/// - 保留原库 `user_version`，让后续 `onUpgrade` 逻辑照常执行；
/// - 通过 SQLite `ATTACH` + `INSERT ... SELECT` 在引擎内直接拷贝，不把
///   大账本明文加载到 Dart 内存。
///
/// 返回值：true 表示执行了迁移；false 表示无需迁移（文件不存在或已是加密库）。
Future<bool> migratePlainSqliteToEncrypted({
  required String sourcePath,
  required Future<Database> Function(String path) openEncrypted,
}) async {
  final source = File(sourcePath);
  if (!await source.exists()) return false;
  // 仅当文件头是标准明文 SQLite 格式时才迁移；SQLCipher 文件头为随机盐。
  const header = 'SQLite format 3';
  final bytes = await source.openRead(0, header.length).first;
  if (bytes.length < header.length) return false;
  final first = String.fromCharCodes(bytes);
  if (first != header) return false;

  final stamp = DateTime.now().millisecondsSinceEpoch;
  final tmpPath = '$sourcePath.sqlcipher-$stamp.tmp';
  final legacyPath = '$sourcePath.plain-legacy-$stamp';
  final tmp = File(tmpPath);
  Database? enc;
  try {
    for (final suffix in const ['', '-wal', '-shm']) {
      final f = File('$tmpPath$suffix');
      if (await f.exists()) await f.delete();
    }
    enc = await openEncrypted(tmpPath);
    // 以空密钥只读挂载旧明文库（SQLCipher 支持 KEY '' 读取明文库）。
    await enc.execute("ATTACH DATABASE ? AS plaintext KEY ''", [sourcePath]);
    final objects = await enc
        .rawQuery("SELECT type, name, sql FROM plaintext.sqlite_master "
            "WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'");
    final tables = <String>[];
    for (final row in objects) {
      final type = '${row['type']}';
      final name = '${row['name']}';
      final sql = '${row['sql']}';
      if (type == 'table') {
        await enc.execute(sql);
        tables.add(name);
      }
    }
    for (final row in objects) {
      final type = '${row['type']}';
      final sql = '${row['sql']}';
      if (type != 'table') {
        await enc.execute(sql);
      }
    }
    for (final name in tables) {
      final quoted = '"${name.replaceAll('"', '""')}"';
      await enc
          .execute('INSERT INTO main.$quoted SELECT * FROM plaintext.$quoted');
    }
    var userVersion = 0;
    try {
      final uv = await enc.rawQuery('PRAGMA plaintext.user_version');
      if (uv.isNotEmpty) {
        final v = uv.first.values.first;
        if (v is int) userVersion = v;
      }
    } catch (_) {}
    await enc.execute('DETACH DATABASE plaintext');
    if (userVersion > 0) {
      await enc.execute('PRAGMA main.user_version = $userVersion');
    }
    await enc.close();
    enc = null;

    // 先把原明文库（含 WAL/SHM 旁文件）整体挪到备份名，再原子换入新库。
    await source.rename(legacyPath);
    for (final suffix in const ['-wal', '-shm']) {
      final side = File('$sourcePath$suffix');
      if (await side.exists()) {
        try {
          await side.rename('$legacyPath$suffix');
        } catch (_) {}
      }
    }
    try {
      await tmp.rename(sourcePath);
    } catch (e) {
      // 换入失败：把原明文库挪回去，保证用户数据仍可用。
      try {
        if (await File(legacyPath).exists()) {
          await File(legacyPath).rename(sourcePath);
        }
      } catch (_) {}
      rethrow;
    }
    return true;
  } catch (_) {
    try {
      await enc?.close();
    } catch (_) {}
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    rethrow;
  }
}
