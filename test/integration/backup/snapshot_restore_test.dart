import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(
      () async => dir = await Directory.systemTemp.createTemp('youshu-snap-'));
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('列出并读取指定日期快照', () {
    final path = '${dir.path}/state.json';
    final file = JsonStoreFile(path);

    // 造两条不同日期的快照
    final day1 = DateTime(2026, 12, 1, 10);
    final day2 = DateTime(2026, 12, 5, 10);
    final s1 = IcostState.fromJson(<String, dynamic>{
      'records': [
        {'id': 'r1', 'type': 'expense', 'amount': 10}
      ],
    });
    final s2 = IcostState.fromJson(<String, dynamic>{
      'records': [
        {'id': 'r1', 'type': 'expense', 'amount': 10},
        {'id': 'r2', 'type': 'expense', 'amount': 20},
      ],
    });
    file.save(s1);
    expect(file.snapshot(now: day1), isNotNull);
    file.save(s2);
    expect(file.snapshot(now: day2), isNotNull);

    final snaps = file.listSnapshots();
    expect(snaps.length, 2);
    // 倒序：12-05 在前
    expect(snaps.first.id, '2026-12-05');
    expect(snaps.first.count, 2);
    expect(snaps.last.id, '2026-12-01');
    expect(snaps.last.count, 1);

    // 读取指定日期快照原文，条数正确
    final text = file.readSnapshotText('2026-12-01');
    expect(text, isNotNull);
    final data = jsonDecode(text!);
    expect((data['records'] as List).length, 1);
    expect(file.readSnapshotText('2026-01-01'), isNull);
  });
}
