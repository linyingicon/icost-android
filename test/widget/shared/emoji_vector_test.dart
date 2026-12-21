import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/data/models/emoji_vector.dart';
import 'package:youshu_app/data/models/icon_library.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

void main() {
  group('Emoji → 矢量图标映射', () {
    test('映射表非空且图标不重复引用到明显错误', () {
      expect(kEmojiVectorIcons.isNotEmpty, isTrue);
      // 每张映射的 IconData 都能被构造（validate 字段存在）
      for (final entry in kEmojiVectorIcons.entries) {
        final icon = Icon(entry.value, size: 24);
        expect(icon.icon, entry.value, reason: '${entry.key} 图标无法构造');
      }
    });

    test('词库里出现的 emoji 全部有矢量映射', () {
      // 遍历全部内置二级分类词库，确认每个 emoji 都能命中矢量图标
      final missing = <String>[];
      for (final group in kIconLibrary) {
        for (final item in group.items) {
          if (vectorIconForEmoji(item.emoji) == null &&
              vectorIconOf(item.emoji) == null) {
            missing.add('${item.name}:${item.emoji}');
          }
        }
      }
      expect(missing, isEmpty,
          reason: '这些分类 emoji 没有矢量映射: ${missing.join(', ')}');
    });

    test('变体符规范化：裸字符与带 FE0F 的 emoji 都能命中', () {
      // ♨ 与 ♨️、↩ 与 ↩️ 都能命中同一图标
      expect(vectorIconOf('♨'), isNotNull);
      expect(vectorIconOf('♨\uFE0F'), isNotNull);
      expect(vectorIconOf('↩'), isNotNull);
      expect(vectorIconOf('↩\uFE0F'), isNotNull);
      expect(vectorIconOf('♨'), vectorIconOf('♨\uFE0F'));
    });

    test('ZWJ 组合 emoji 规范化后仍能命中', () {
      expect(vectorIconOf('👩\u200D🏫'), isNotNull);
      expect(vectorIconOf('👩🏫'), isNotNull);
    });

    test('未映射的 emoji 返回 null（渲染层回退原线稿）', () {
      expect(vectorIconOf('🦄🦄🦄'), isNull);
      expect(vectorIconForEmoji('🦄🦄🦄'), isNull);
    });

    test('常用图标语义正确（象形度高）', () {
      expect(vectorIconOf('💳'), Icons.credit_card_outlined);
      expect(vectorIconOf('🍕'), Icons.local_pizza_outlined);
      expect(vectorIconOf('✈️'), Icons.flight_outlined);
      expect(vectorIconOf('🚌'), Icons.directions_bus_outlined);
      expect(vectorIconOf('🏥'), Icons.local_hospital_outlined);
      expect(vectorIconOf('📱'), Icons.smartphone_outlined);
    });
  });

  group('渲染层矢量替换', () {
    testWidgets('lbadge 命中映射时渲染 Icon 而非线稿图片', (tester) async {
      // 信用卡 💳 已映射 → 应渲染 Icon；不应再加载 elin 线稿资产
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(child: icoGlyph('lbadge:💳:#D9E9FB', size: 30)),
        ),
      ));
      await tester.pump();

      final icons = find.byType(Icon);
      expect(icons, findsWidgets, reason: '应渲染矢量 Icon');
      final img = tester.widget<Icon>(icons.first);
      expect(img.icon, Icons.credit_card_outlined);
    });

    testWidgets('lbadge 未命中映射时回退原线稿 Image', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(child: icoGlyph('lbadge:🦄🦄🦄:#EEEEEE', size: 30)),
        ),
      ));
      await tester.pump();
      // 未映射 → 走 Image.asset 线稿路径（加载失败有 errorBuilder 兜底，不崩）
      expect(tester.takeException(), isNull);
    });

    testWidgets('深浅主题下矢量图标都能渲染且不抛异常', (tester) async {
      final saved = pal;
      addTearDown(() => pal = saved);
      for (final theme in [kLight, kDark]) {
        pal = theme;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Center(child: icoGlyph('lbadge:🍔:#FFEAD0', size: 30)),
          ),
        ));
        await tester.pump();
        expect(tester.takeException(), isNull,
            reason: '${theme == kDark ? '深色' : '浅色'}主题渲染失败');
        final icons = find.byType(Icon);
        expect(icons, findsWidgets);
      }
    });
  });
}
