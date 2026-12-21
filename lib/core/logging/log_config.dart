/// 日志配置与脱敏规则（P1-05 / 目录重构）。
library;

class AppLogConfig {
  AppLogConfig._();

  /// 内存中最多保留的最近日志条数（环形缓存上限）。
  static const int maxRecentEntries = 200;

  /// 脱敏：把文本里的密码、密钥、Token、鉴权头等替换为 `***`。
  ///
  /// 只处理文本本身，不做任何 IO；不会修改原始业务数据。
  static String redactSensitive(String text) {
    if (text.isEmpty) return text;
    var out = text;
    // 0) 常见 Token：Bearer <token>（先脱敏，避免 key=value 规则只吃掉 Bearer 而漏掉 token 本体）
    out = out.replaceAllMapped(
      RegExp(r'\bBearer\s+[A-Za-z0-9._\-]+', caseSensitive: false),
      (_) => 'Bearer ***',
    );
    // 0b) Authorization: Basic/Digest <凭据>：值里带空格，普通的 key=value
    //     规则只吃到一个词，会把 Base64 凭据本体留在日志里。
    out = out.replaceAllMapped(
      RegExp(r'''(authorization\s*[:=]\s*)(basic|digest)\s+[^\s,;"']+''',
          caseSensitive: false),
      (m) => '${m[1]}${m[2]} ***',
    );
    // 0c) 引号包裹且值内可能含空格的敏感键（如 JSON 里的密码）
    out = out.replaceAllMapped(
      RegExp(
        r'''(["'])(password|passwd|pwd|pass|secret|token|apikey|api_key|authorization|credential)\1\s*[:=]\s*"([^"]*)"''',
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]}${m[1]}: "***"',
    );
    // 1) key=value / "key": "value" 形式的敏感键
    out = out.replaceAllMapped(
      RegExp(
        r'''(["']?)(password|passwd|pwd|pass|secret|token|apikey|api_key|authorization|credential|storePassword|keyPassword)\1\s*[:=]\s*(["']?)([^\s"',;}]+)\3''',
        caseSensitive: false,
      ),
      (m) => '${m[1]}${m[2]}${m[1]}: "***"',
    );
    // 2) 中文键：密码/口令/密钥/令牌
    out = out.replaceAllMapped(
      RegExp(r'(密码|口令|密钥|令牌)\s*[:：=]?\s*[^\s,，;；)]+'),
      (m) => '${m[1]}=***',
    );
    // 3) PEM 私钥块
    out = out.replaceAll(
      RegExp(
          r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----'),
      '[REDACTED PRIVATE KEY]',
    );
    return out;
  }
}
