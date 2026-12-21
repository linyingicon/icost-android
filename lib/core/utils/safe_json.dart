/// 统一的安全 JSON 解析工具（P1-03）。
///
/// 所有从 JSON / Map 读取字段的代码都通过这里的函数取值：
/// - 非法数字（`NaN` / `Infinity` / 无法解析的字符串）一律按 0 处理，
///   避免脏数据污染金额计算并导致界面崩溃。
/// - 类型不符（本该是 List 却是 String 等）回退为空集合，不抛异常。
/// - 未知字段由调用方保留在原始 Map 中，本工具不做丢弃（不修改入参）。
///
/// 依赖方向：core 不依赖业务层（data / ui / controllers）。
library;

import 'dart:convert' show jsonDecode;

/// 读取数值：数字原样返回（有限值），字符串尝试解析，其余 / 非法返回 0。
num jsonNum(dynamic v) {
  num n = v is num ? v : (v == null ? 0 : num.tryParse('$v') ?? 0);
  if (n.isNaN || n.isInfinite) return 0;
  return n;
}

/// 读取整数：小数按截断（向零取整）处理；非法返回 [fallback]。
int jsonInt(dynamic v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) {
    if (v.isNaN || v.isInfinite) return fallback;
    return v.toInt();
  }
  final n = num.tryParse('$v');
  if (n == null || n.isNaN || n.isInfinite) return fallback;
  return n.toInt();
}

/// 读取浮点数：非法返回 0。
double jsonDouble(dynamic v) => jsonNum(v).toDouble();

/// 读取字符串：null 时返回 [fallback]，其余 `$v`。
String jsonString(dynamic v, [String fallback = '']) =>
    v == null ? fallback : '$v';

/// 读取可空字符串：仅 null 返回 null（空串保留）。
String? jsonStringOrNull(dynamic v) => v == null ? null : '$v';

/// 读取布尔：仅 `true` 视为 true（与历史数据口径一致，避免 "false" 字符串误判）。
bool jsonBool(dynamic v) => v == true;

/// 读取字符串列表：非 List 返回空列表；元素统一转字符串。
List<String> jsonStringList(dynamic v) =>
    v is List ? v.map((e) => '$e').toList() : const <String>[];

/// 读取为 `Map<String, dynamic>`：非 Map 返回空 Map；key 统一转字符串（浅拷贝）。
Map<String, dynamic> jsonMap(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};

/// 读取为 `Map<String, dynamic>`：类型已是 `Map<String, dynamic>` 时复用同一引用
/// （保持「视图包住原始 Map、写回能落回 state」的语义）。
Map<String, dynamic> jsonMapRef(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry('$k', val));
  return <String, dynamic>{};
}

/// 读取 Map 列表：非 List 返回空；元素不是 Map 的项会被跳过。
List<Map<String, dynamic>> jsonMapList(dynamic v) {
  if (v is! List) return <Map<String, dynamic>>[];
  final out = <Map<String, dynamic>>[];
  for (final e in v) {
    if (e is Map<String, dynamic>) {
      out.add(e);
    } else if (e is Map) {
      out.add(e.map((k, val) => MapEntry('$k', val)));
    }
  }
  return out;
}

/// 容错解码顶层 JSON 对象：无法解析 / 非对象时返回 `null`，未知字段原样保留。
Map<String, dynamic>? decodeJsonObjectOrNull(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return decoded.map((k, v) => MapEntry('$k', v));
    return null;
  } catch (_) {
    return null;
  }
}
