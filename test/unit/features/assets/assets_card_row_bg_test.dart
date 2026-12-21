import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// 净资产卡内几行（授信额度 / 财务健康 / 换汇盈亏 / 多币种）改用「白底 + 细描边」，
/// 与外层白色卡片融为一体，靠 0.5px 分隔线分层，去掉原先突兀的浅灰块。
void main() {
  test('净资产卡入口行不再用浅灰 surfaceAlt 底色', () {
    final src = File('lib/features/assets/presentation/pages/assets_page.dart')
        .readAsStringSync();
    // 授信 / 财务健康 / 换汇 / 多币种 四个入口行的装饰块
    final lines = src.split('\n');
    for (final key in [
      '授信额度',
      '财务健康 · 资产配置',
      '换汇盈亏总账',
      '多币种净资产',
    ]) {
      // 兼容国际化包裹：Text('key') 或 Text(tr('key'))
      final idx = lines.indexWhere(
          (l) => l.contains("Text('$key'") || l.contains("Text(tr('$key')"));
      expect(idx, greaterThanOrEqualTo(0), reason: '应包含 $key 的 Text 行');
      // 从该行往上找最近的 decoration 块，确认用的是白底 + 描边而非灰色
      final window =
          lines.sublist((idx - 16).clamp(0, idx).toInt(), idx + 1).join('\n');
      expect(window.contains('color: pal.surface,'), isTrue,
          reason: '$key 行底色应为白色 pal.surface');
      expect(window.contains('pal.separator.withValues(alpha: 0.7)'), isTrue,
          reason: '$key 行应有细描边分层');
    }
  });
}
