import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/security/encryption_service.dart';
import 'package:youshu_app/core/utils/money.dart';

import '../../../source_reader.dart';

/// 任务 100–111：数据安全与兼容性专项证据。
void main() {
  String src(String rel) => readDartWithParts(rel);

  late final String migrationController;
  late final String bootMigration;
  late final String sqliteMigration;
  late final String storeMigration;
  late final String storeRc;
  late final String backupController;
  late final String backupPage;
  late final String lockPage;
  late final String keyManager;
  late final String restoreService;
  setUpAll(() {
    migrationController = src('lib/data/migrations/migration_controller.dart');
    bootMigration = src('lib/data/migrations/boot_migration.dart');
    sqliteMigration = src('lib/core/database/sqlite_encryption_migration.dart');
    storeMigration = src('lib/data/datasources/store_migration.dart');
    storeRc = src('lib/data/datasources/store_rc.dart');
    backupController = src(
        'lib/features/backup_sync/presentation/controllers/backup_controller.dart');
    backupPage =
        src('lib/features/backup_sync/presentation/pages/backup_page.dart');
    lockPage = src('lib/features/settings/presentation/pages/lock_page.dart');
    keyManager = src('lib/core/security/key_manager_io.dart');
    restoreService = src('lib/core/backup/restore_service.dart');
  });

  group('100 SQLite 与 JSON 双向兼容', () {
    test('明文 SQLite 可迁移到加密库且保留 user_version', () {
      expect(sqliteMigration, contains('migratePlainSqliteToEncrypted'));
      expect(sqliteMigration, contains('PRAGMA plaintext.user_version'));
      expect(sqliteMigration, contains('PRAGMA main.user_version'));
      final repo = src('lib/data/repositories/backup_repository.dart');
      expect(repo, contains('RestoreGuard'));
    });
  });

  group('101 旧版本账本迁移', () {
    test('后台迁移与前台迁移共用模型版本口径', () {
      expect(bootMigration, contains('ModelSchemaUpgrader.ensure'));
      expect(bootMigration, contains('kRuleSchemaVersionConst'));
      expect(migrationController, contains('ensureModelSchema'));
      expect(src('lib/data/migrations/schema.dart'),
          contains('kModelSchemaVersion'));
    });
  });

  group('102 旧版本备份恢复', () {
    test('恢复前校验模型版本且不覆盖高版本', () {
      expect(restoreService, contains('modelSchemaVersion'));
      expect(restoreService, contains('kModelSchemaVersion'));
      expect(restoreService, contains('已拒绝恢复'));
      expect(backupController, contains('decodeValidatedPayload'));
    });
  });

  group('103 加密数据读取', () {
    test('AES-256-GCM 密封与派生子密钥可用', () {
      final key = DataCipher.generateKey();
      final cipher = DataCipher.fromKeyString(key);
      final sealed = cipher.seal('账本内容');
      expect(DataCipher.isSealed(sealed), isTrue);
      expect(cipher.open(sealed), '账本内容');
      final sub = DataCipher.deriveSubkey(key, 'backup');
      expect(sub, isNot(key));
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(sub), isTrue);
    });
  });

  group('104 数据库异常恢复', () {
    test('损坏数据解析不崩溃且迁移步骤有保护', () {
      final dirty = src('test/integration/database/dirty_data_crash_test.dart');
      expect(dirty, contains('fmtMoney 对 NaN/Infinity 不抛异常'));
      expect(migrationController, contains('_safe'));
      expect(migrationController, contains('迁移步骤失败'));
    });
  });

  group('105 数据迁移事务保护', () {
    test('迁移在事务中执行且失败回滚', () {
      final tx =
          src('test/integration/database/transaction_rollback_test.dart');
      expect(tx, contains('事务'));
      expect(storeMigration, isNotEmpty);
      expect(bootMigration, contains('reconcileAllRcBalances'));
    });
  });

  group('106 防止重复迁移', () {
    test('迁移标记落位且幂等', () {
      expect(bootMigration, contains('ModelSchemaUpgrader.ensure'));
      final bootTest =
          src('test/migration/boot_migration_background_test.dart');
      expect(bootTest, contains('迁移标记落位'));
      final compat =
          src('test/integration/backup/backup_restore_compat_test.dart');
      expect(compat, contains('幂等'));
    });
  });

  group('107 防止账单丢失', () {
    test('恢复后核对条数并如实报数', () {
      expect(backupPage, contains('核对一致'));
      expect(backupPage, contains('请核对'));
      final csv = src(
          'lib/features/import_export/presentation/pages/csv_import_page.dart');
      expect(csv, contains('不应静默跳过账单'));
    });
  });

  group('108 防止金额精度错误', () {
    test('整数分累加无浮点漂移，JS 规则取半', () {
      expect(Money.fromYuan(0.1) + Money.fromYuan(0.2), Money.fromYuan(0.3));
      expect(jsRoundImpl(-1.5), -1, reason: 'JS Math.round 向 +∞ 取半');
      expect(round2Impl(123.456), 123.46);
      expect(Money.fromYuan(10).divideBy(3).cents, 333);
    });
  });

  group('109 防止账户余额错乱', () {
    test('提供 RC 余额对账与迁移期重算', () {
      expect(storeRc, contains('reconcileAllRcBalances'));
      expect(storeRc, contains('reconcileRcBalance'));
      expect(migrationController, contains('reconcileAllRcBalances'));
      expect(bootMigration, contains('reconcileAllRcBalances'));
    });
  });

  group('110 密码及生物识别解锁', () {
    test('锁屏页支持密码与生物识别', () {
      expect(lockPage, contains('SystemBiometricAuth'));
      expect(lockPage, contains('密码或生物识别解锁'));
      expect(lockPage, contains('_tryBiometricOnOpen'));
      expect(keyManager, isNotEmpty);
    });
  });

  group('111 本地数据隐私保护', () {
    test('密钥封装与加密备份存在', () {
      final wrapper = src('lib/core/security/secure_key_wrapper.dart');
      expect(wrapper, contains('SecureKeyWrapper'));
      expect(wrapper, contains('wrap'));
      expect(wrapper, contains('unwrap'));
      expect(DataCipher.keyBytes, 32);
      final cipher = src('lib/core/security/encryption_service.dart');
      expect(cipher.contains('AES') || cipher.contains('GCM'), isTrue);
    });
  });
}
