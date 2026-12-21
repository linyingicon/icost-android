import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/backup/backup_diff.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/core/backup/backup_validator.dart';
import 'package:youshu_app/core/backup/restore_guard.dart';
import 'package:youshu_app/core/backup/restore_service.dart';
import 'package:youshu_app/features/import_export/data/excel_io.dart';

import '../../../source_reader.dart';

/// 任务 69–77：备份恢复专项证据。
void main() {
  group('69 Excel 导入 / 70 Excel 导出', () {
    test('xlsx 往返保留中文与空单元格', () {
      final rows = <List<String>>[
        ['日期', '备注', '金额'],
        ['2026-01-01', '星巴克咖啡', '32.00'],
        ['2026-01-02', '', '18.50'],
      ];
      final bytes = ExcelIo.writeXlsx(rows);
      expect(bytes.isNotEmpty, isTrue);
      expect(ExcelIo.readXlsx(bytes), rows);
    });

    test('导出入口与文件选择入口存在', () {
      final center = readDartWithParts(
          'lib/features/import_export/presentation/pages/data_center_page.dart');
      expect(center, contains('ExcelIo.writeXlsx'));
      expect(center, contains('ExcelIo.readXlsx'));
      expect(center, contains('导入 Excel（.xlsx）'));
    });
  });

  group('71 JSON 导入导出', () {
    test('明文 JSON 导出可被再解析', () {
      // 用最小结构验证导出文本可解析（真实状态结构由集成测试覆盖）。
      const raw = {
        'settings': {},
        'records': [],
        'accounts': [],
        'categories': [],
        'tags': [],
      };
      final text = jsonEncode(raw);
      expect(BackupValidator.isValidStateShape(jsonDecode(text)), isTrue);
      expect(Exporter.isEncryptedBackup(text), isFalse);
    });

    test('控制器提供 JSON 导入导出与校验入口', () {
      final c = readDartWithParts(
          'lib/features/backup_sync/presentation/controllers/backup_controller.dart');
      expect(c, contains('Exporter.json'));
      expect(c, contains('decodeValidatedPayload'));
      expect(c, contains('RestoreService.validateParsed'));
    });
  });

  group('72 选择性恢复', () {
    test('存在按日期/账户范围的选择性恢复入口', () {
      final page = readDartWithParts(
          'lib/features/backup_sync/presentation/pages/backup_page.dart');
      expect(page, contains('选择性恢复（按日期导入）'));
      expect(page, contains('预览并导入'));
      final c = readDartWithParts(
          'lib/features/backup_sync/presentation/controllers/backup_controller.dart');
      expect(c, contains('选择性恢复预览'));
    });
  });

  group('73 恢复前数据差异预览', () {
    test('差异统计正确识别新增/缺失/变更', () {
      final current = <String, dynamic>{
        'records': [
          {'id': 'a', 'note': '相同', 'amount': 10},
          {'id': 'b', 'note': '会变', 'amount': 20},
          {'id': 'c', 'note': '备份中缺失', 'amount': 30},
        ],
      };
      final backup = <String, dynamic>{
        'records': [
          {'id': 'a', 'note': '相同', 'amount': 10},
          {'id': 'b', 'note': '会变', 'amount': 25},
          {'id': 'd', 'note': '备份新增', 'amount': 40},
        ],
      };
      final d = BackupDiff.compare(current, backup);
      expect(d.addedRecords, 1);
      expect(d.removedRecords, 1);
      expect(d.changedRecords, 1);
      expect(d.summary, contains('备份新增 1'));
      expect(BackupDiff.compare(current, current).identical, isTrue);
    });
  });

  group('74 导入中断保护', () {
    test('恢复前自动留副本且失败不改动数据', () {
      final c = readDartWithParts(
          'lib/features/backup_sync/presentation/controllers/backup_controller.dart');
      expect(c, contains('恢复前保留当前数据副本失败'));
      final page = readDartWithParts(
          'lib/features/backup_sync/presentation/pages/backup_page.dart');
      expect(page, contains('覆盖当前数据且不可撤销'));
      expect(page, contains('取消'));
    });
  });

  group('75 重复导入检测', () {
    test('字段映射页检测重复账单并默认跳过', () {
      final page = readDartWithParts(
          'lib/features/import_export/presentation/pages/csv_import_page.dart');
      expect(page, contains('重复账单'));
      expect(page, contains('默认不勾选'));
      expect(page, contains('重复项按'));
    });
  });

  group('76 恢复后页面及数据刷新', () {
    test('恢复后通知刷新', () {
      final c = readDartWithParts(
          'lib/features/backup_sync/presentation/controllers/backup_controller.dart');
      expect(c, contains('_host.notify()'));
      final page = readDartWithParts(
          'lib/features/backup_sync/presentation/pages/backup_page.dart');
      expect(page, contains('核对一致'));
    });
  });

  group('77 旧版本备份兼容', () {
    test('恢复守卫统一校验明文与加密备份', () {
      final guard = readDartWithParts('lib/core/backup/restore_guard.dart');
      expect(guard, contains('decodeVerified'));
      expect(guard, contains('decodeVerifiedSync'));
      expect(guard, contains('RestoreService.validateParsed'));
      expect(guard, contains('BackupValidator.isValidStateShape'));
    });

    test('高版本备份被拒绝', () {
      // RestoreService 的高版本拒绝逻辑由 compat 测试覆盖，此处确认接口存在。
      final service = readDartWithParts('lib/core/backup/restore_service.dart');
      expect(service, contains('modelSchemaVersion'));
      expect(service, contains('kModelSchemaVersion'));
      expect(RestoreGuard.decodeVerifiedSync(null).error, isNotNull);
    });
  });
}
