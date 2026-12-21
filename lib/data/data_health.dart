/// 数据健康检查（P0-10）。
///
/// 只检查、只报告，**绝不修改 / 清空任何用户数据**。
/// 区分可恢复问题（可通过恢复备份 / 重新导入解决）与不可恢复问题，
/// 供界面展示修复报告与人工恢复入口（数据中心 / 备份与恢复）。
library;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/migrations/schema.dart';

enum DataHealthSeverity { info, warning, recoverable, fatal }

class DataHealthIssue {
  const DataHealthIssue({
    required this.code,
    required this.message,
    required this.severity,
    this.count = 0,
    this.samples = const [],
    this.canAutoRepair = false,
  });

  final String code;
  final String message;
  final DataHealthSeverity severity;
  final int count;
  final List<String> samples;
  final bool canAutoRepair;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'code': code,
        'message': message,
        'severity': severity.name,
        'count': count,
        'samples': samples,
        'canAutoRepair': canAutoRepair,
      };
}

class DataHealthReport {
  const DataHealthReport({
    required this.issues,
    required this.checkedAt,
    required this.recordCount,
    required this.accountCount,
  });

  final List<DataHealthIssue> issues;
  final DateTime checkedAt;
  final int recordCount;
  final int accountCount;

  bool get isHealthy => issues.every((i) =>
      i.severity == DataHealthSeverity.info ||
      i.severity == DataHealthSeverity.warning);

  bool get hasRecoverableIssues =>
      issues.any((i) => i.severity == DataHealthSeverity.recoverable);

  bool get hasFatalIssues =>
      issues.any((i) => i.severity == DataHealthSeverity.fatal);

  String get summary {
    if (issues.isEmpty) return '数据健康检查通过';
    final parts =
        issues.map((i) => '${i.message}${i.count > 0 ? '（${i.count}）' : ''}');
    return parts.join('；');
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'checkedAt': checkedAt.toIso8601String(),
        'recordCount': recordCount,
        'accountCount': accountCount,
        'healthy': isHealthy,
        'issues': [for (final i in issues) i.toJson()],
      };
}

class DataHealthChecker {
  const DataHealthChecker._();

  static DataHealthReport check(IcostState state) {
    final issues = <DataHealthIssue>[];

    // 1) 模型版本兼容性：高于当前可识别版本只提示，不拒绝读取。
    final schema = state.modelSchemaVersion;
    if (schema > kModelSchemaVersion) {
      issues.add(DataHealthIssue(
        code: 'schema_newer',
        message: '数据版本高于当前应用支持的版本（$schema > $kModelSchemaVersion），已按兼容模式读取',
        severity: DataHealthSeverity.warning,
      ));
    }

    // 2) 账户主键重复 / 缺失。
    final accountIds = <String>{};
    final duplicateAccounts = <String>[];
    final badAccountIds = <String>[];
    for (final a in state.accounts) {
      final id = a.id.trim();
      if (id.isEmpty) {
        badAccountIds.add('(空)');
      } else if (!accountIds.add(id)) {
        duplicateAccounts.add(id);
      }
    }
    if (duplicateAccounts.isNotEmpty) {
      issues.add(DataHealthIssue(
        code: 'duplicate_account_ids',
        message: '存在重复的账户编号，可能导致余额统计错乱',
        severity: DataHealthSeverity.recoverable,
        count: duplicateAccounts.length,
        samples: duplicateAccounts.take(5).toList(),
      ));
    }
    if (badAccountIds.isNotEmpty) {
      issues.add(DataHealthIssue(
        code: 'missing_account_ids',
        message: '存在缺少编号的账户',
        severity: DataHealthSeverity.recoverable,
        count: badAccountIds.length,
      ));
    }

    // 3) 账单主键重复 / 缺失、金额非法。
    final recordIds = <String>{};
    final duplicateRecords = <String>[];
    final badAmounts = <String>[];
    var missingAccountRefs = 0;
    var missingTransferTargets = 0;
    final unknownSeverity = accountIds.isEmpty
        ? DataHealthSeverity.warning
        : DataHealthSeverity.warning;
    for (final r in state.records) {
      final id = '${r.raw['id'] ?? ''}'.trim();
      if (id.isNotEmpty && !recordIds.add(id)) {
        duplicateRecords.add(id);
      }
      final amt = r.raw['amount'];
      if (amt is! num || !amt.isFinite || amt < 0) {
        badAmounts.add(id.isEmpty ? '?' : id);
      }
      final accId = '${r.raw['accountId'] ?? ''}'.trim();
      if (accId.isNotEmpty && !accountIds.contains(accId)) {
        missingAccountRefs++;
      }
      final toId = '${r.raw['toAccountId'] ?? ''}'.trim();
      if (toId.isNotEmpty && !accountIds.contains(toId)) {
        missingTransferTargets++;
      }
    }
    if (duplicateRecords.isNotEmpty) {
      issues.add(DataHealthIssue(
        code: 'duplicate_record_ids',
        message: '存在重复的账单编号，可能导致同步去重丢单',
        severity: DataHealthSeverity.recoverable,
        count: duplicateRecords.length,
        samples: duplicateRecords.take(5).toList(),
      ));
    }
    if (badAmounts.isNotEmpty) {
      issues.add(DataHealthIssue(
        code: 'invalid_amounts',
        message: '存在金额非法（非数字 / NaN / 负数）的账单',
        severity: DataHealthSeverity.recoverable,
        count: badAmounts.length,
        samples: badAmounts.take(5).toList(),
      ));
    }
    if (missingAccountRefs > 0 || missingTransferTargets > 0) {
      issues.add(DataHealthIssue(
        code: 'orphan_account_refs',
        message: '存在关联不到有效账户的账单',
        severity: unknownSeverity,
        count: missingAccountRefs + missingTransferTargets,
        samples: [
          if (missingAccountRefs > 0) '账户引用缺失 $missingAccountRefs 笔',
          if (missingTransferTargets > 0) '转入账户缺失 $missingTransferTargets 笔',
        ],
      ));
    }

    // 4) 权益券包主键重复。
    final benefitIds = <String>{};
    final dupBenefits = <String>[];
    for (final b in state.benefits) {
      final id = '${b.raw['id'] ?? ''}'.trim();
      if (id.isNotEmpty && !benefitIds.add(id)) dupBenefits.add(id);
    }
    if (dupBenefits.isNotEmpty) {
      issues.add(DataHealthIssue(
        code: 'duplicate_benefit_ids',
        message: '存在重复的券包编号',
        severity: DataHealthSeverity.recoverable,
        count: dupBenefits.length,
        samples: dupBenefits.take(5).toList(),
      ));
    }

    // 5) 账本至少有一个；缺失只提示，不自动创建覆盖。
    if (state.ledgers.isEmpty) {
      issues.add(const DataHealthIssue(
        code: 'missing_ledgers',
        message: '账本列表为空，界面可能无法按账本筛选',
        severity: DataHealthSeverity.warning,
      ));
    }

    return DataHealthReport(
      issues: issues,
      checkedAt: DateTime.now(),
      recordCount: state.records.length,
      accountCount: state.accounts.length,
    );
  }
}
