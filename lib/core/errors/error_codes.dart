/// 应用稳定错误码（P1-05）。
library;

/// 稳定错误码。格式：`E_<域>`，避免把中文文案当错误码使用。
enum AppErrorCode {
  unknown('E_UNKNOWN'),
  validation('E_VALIDATION'),
  notFound('E_NOT_FOUND'),
  conflict('E_CONFLICT'),
  database('E_DATABASE'),
  storage('E_STORAGE'),
  migration('E_MIGRATION'),
  sync('E_SYNC'),
  backup('E_BACKUP'),
  crypto('E_CRYPTO');

  const AppErrorCode(this.code);

  /// 稳定字符串码，写入日志 / 诊断信息。
  final String code;

  /// 默认的友好用户提示（简体中文，可由界面层再走 i18n 翻译）。
  String get defaultUserMessage {
    switch (this) {
      case AppErrorCode.validation:
        return '输入内容有误，请检查后重试';
      case AppErrorCode.notFound:
        return '未找到对应的数据';
      case AppErrorCode.conflict:
        return '数据已被修改，请刷新后重试';
      case AppErrorCode.database:
        return '数据读取或写入失败，请稍后重试';
      case AppErrorCode.storage:
        return '本地存储暂时不可用，请检查存储空间';
      case AppErrorCode.migration:
        return '旧数据升级失败，原始数据已保留';
      case AppErrorCode.sync:
        return '同步失败，请检查网络后重试';
      case AppErrorCode.backup:
        return '备份或恢复失败，请稍后重试';
      case AppErrorCode.crypto:
        return '数据解密失败，请检查密钥或备份';
      case AppErrorCode.unknown:
        return '操作失败，请重试';
    }
  }
}
