import 'dart:convert';

import 'package:http/http.dart' as http;

/// 在线汇率服务：从公开汇率源拉取「1 单位外币 = ? 本位币」的中间价。
///
/// 设计要点：
/// - 注入 http.Client 便于单元测试；不传则用默认客户端。
/// - 汇率统一以 CNY 为基准拉取再换算到目标本位币，避免依赖各 API 的 base 参数。
/// - 只返回数值，不直接写 Store：由调用方决定是否覆盖 autoRates 槽，
///   手动设置的汇率始终优先（rateOf 已有此规则）。
class OnlineRateService {
  final http.Client _client;

  /// open.er-api.com 免费公开接口，无需 key。返回 rates 为「1 CNY = ? 币种」。
  static const String endpoint = 'https://open.er-api.com/v6/latest/CNY';

  OnlineRateService({http.Client? client}) : _client = client ?? http.Client();

  /// 拉取相对 CNY 的汇率表：返回 {code: 1 CNY 可换多少 code}。
  /// 失败（网络 / 解析 / 状态非 200）时抛异常，由调用方回退。
  Future<Map<String, double>> fetchRatesAgainstCny() async {
    final resp = await _client
        .get(Uri.parse(endpoint))
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) {
      throw Exception('汇率接口返回 ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body);
    if (data is! Map || data['rates'] is! Map) {
      throw const FormatException('汇率数据格式无效');
    }
    final out = <String, double>{};
    (data['rates'] as Map).forEach((k, v) {
      if (v is num && v > 0) out['$k'] = v.toDouble();
    });
    if (out.isEmpty) throw const FormatException('汇率数据为空');
    return out;
  }

  /// 拉取并换算为「1 单位各币种 = ? base」的中间价，供写入 autoRates。
  /// [codes] 为需要关注的外币；base 自身返回 1.0。
  Future<Map<String, double>> fetchRatesInBase(String base,
      {required Set<String> codes}) async {
    final raw = await fetchRatesAgainstCny();
    final cnyToBase = base == 'CNY' ? 1.0 : (raw[base] ?? 0);
    if (cnyToBase <= 0) throw Exception('不支持的本位币 $base');
    final out = <String, double>{base: 1.0};
    for (final code in codes) {
      if (code == base) continue;
      final cnyToCode = raw[code];
      if (cnyToCode == null || cnyToCode <= 0) continue;
      // 1 code = (1 / cnyToCode) CNY = (1 / cnyToCode) * cnyToBase base
      out[code] = cnyToBase / cnyToCode;
    }
    return out;
  }

  void close() => _client.close();
}
