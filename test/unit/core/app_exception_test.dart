import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/errors/app_exception.dart';

void main() {
  group('AppException 体系', () {
    test('所有错误码都有非空默认用户提示', () {
      for (final code in AppErrorCode.values) {
        expect(code.defaultUserMessage, isNotEmpty);
        expect(code.code, startsWith('E_'));
      }
    });

    test('mapToAppException 保留 AppException 原样返回', () {
      final ex = BackupException('快照损坏');
      expect(identical(mapToAppException(ex), ex), isTrue);
    });

    test('StateError 归类为校验异常并保留业务提示作为用户提示', () {
      final e = mapToAppException(StateError('金额必须大于零'));
      expect(e, isA<ValidationException>());
      expect(e.code, AppErrorCode.validation);
      expect(e.userMessage, '金额必须大于零');
      expect(e.cause, isA<StateError>());
    });

    test('SQLite 文本错误归类为数据库异常且可重试', () {
      final e = mapToAppException(Exception('database is locked (sqlite)'));
      expect(e, isA<DatabaseException>());
      expect(e.code, AppErrorCode.database);
      expect(e.retryable, isTrue);
      expect(e.userMessage, isNot(contains('sqlite')));
    });

    test('文件/磁盘错误归类为存储异常', () {
      final e =
          mapToAppException(Exception('disk full: /secret/path/data.json'));
      expect(e, isA<StorageException>());
      expect(e.userMessage, isNot(contains('/secret/path')));
    });

    test('解密错误归类为加解密异常', () {
      final e = mapToAppException(Exception('GCM decrypt failed'));
      expect(e, isA<CryptoException>());
      expect(e.code, AppErrorCode.crypto);
    });

    test('fallbackCode 可强制指定错误域', () {
      final e = mapToAppException(Exception('whatever'),
          fallbackCode: AppErrorCode.sync);
      expect(e, isA<SyncException>());
      expect(e.code, AppErrorCode.sync);
    });

    test('各子类带稳定错误码', () {
      expect(StorageException('x').code, AppErrorCode.storage);
      expect(MigrationException('x').code, AppErrorCode.migration);
      expect(BackupException('x').code, AppErrorCode.backup);
      expect(SyncException('x').code, AppErrorCode.sync);
      expect(DatabaseException('x').code, AppErrorCode.database);
      expect(ValidationException('x').code, AppErrorCode.validation);
      expect(ValidationException('x', userMessage: '好提示').userMessage, '好提示');
    });
  });
}
