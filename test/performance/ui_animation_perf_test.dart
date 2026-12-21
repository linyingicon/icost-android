import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 界面点击 / 滚动动画流畅度回归：
/// - 顶层不再用「监听 controller 每次通知就整树重建」的 ListenableBuilder，
///   改为外观签名驱动，记账等纯数据写入不推倒 MaterialApp。
/// - ThemeData 按亮度 / 强调色缓存，避免每次 build 重跑 ColorScheme.fromSeed。
/// - 大标题折叠栏不再用 useOwnLayer 玻璃，改接近实色，消除滚动每帧高斯合成。
void main() {
  test('顶层改用外观签名重建，避免每次写盘整树重建', () {
    final src = File('lib/app/app.dart').readAsStringSync();
    // 不能再有 ListenableBuilder 包住 controller（原写法：每次 notify 整树重建）
    expect(src.contains('ListenableBuilder'), isFalse,
        reason: '顶层不应再用 ListenableBuilder 监听 controller 触发全树重建');
    // 签名驱动 + 缓存字段必须存在
    expect(src.contains('_computeTopSignature'), isTrue);
    expect(src.contains('_onControllerChanged'), isTrue);
    expect(
        src.contains('controller.addListener(_onControllerChanged)'), isTrue);
    expect(src.contains('ThemeData _theme()'), isTrue);
    expect(src.contains('_cachedThemeKey'), isTrue);
  });

  test('大标题折叠栏不再使用玻璃合成', () {
    final src = File('lib/shared/widgets/common.dart').readAsStringSync();
    expect(src.contains('useOwnLayer: true'), isFalse,
        reason: '折叠标题栏不应再做每帧高斯合成');
    expect(src.contains('GlassContainer'), isFalse);
    // 用接近实色的渐变替代
    expect(src.contains('LinearGradient'), isTrue);
  });

  test('对话框转场不再每帧新建 CurvedAnimation', () {
    final palette = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    final dialog =
        File('lib/shared/widgets/dialogs/dialog.dart').readAsStringSync();
    // 两处 showGeneralDialog 的 transitionBuilder 都改用持有动画对象的组件
    expect(
        palette.contains('AppDialogTransition(animation: anim, child: child)'),
        isTrue);
    expect(
        dialog.contains('AppDialogTransition(animation: anim, child: child)'),
        isTrue);
    // transitionBuilder 内不应再直接构造 CurvedAnimation / Tween
    for (final src in [palette, dialog]) {
      final tb = src.split('transitionBuilder:');
      for (final part in tb.skip(1)) {
        final snippet = part.split(');').first;
        expect(snippet.contains('CurvedAnimation('), isFalse,
            reason: 'transitionBuilder 内不应每帧新建 CurvedAnimation');
      }
    }
    // 曲线动画只在 State.initState 里建一次
    expect(palette.contains('late final Animation<double> _opacity'), isTrue);
    expect(palette.contains('late final Animation<double> _scale'), isTrue);
  });

  testWidgets('AppDialogTransition 动画值随进度正确变化', (tester) async {
    final ctrl = AnimationController(
      vsync: tester,
      duration: const Duration(milliseconds: 240),
    );
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(MaterialApp(
      home: AppDialogTransition(
        animation: ctrl,
        child: const SizedBox(key: Key('dialog-child')),
      ),
    ));
    // 起始：缩放 1.08（略大）、透明 0
    expect(
        tester
            .widget<ScaleTransition>(find.byType(ScaleTransition).first)
            .scale
            .value,
        closeTo(1.08, 0.01));
    ctrl.value = 1.0;
    await tester.pump();
    // 结束：缩放 1.0、透明 1
    expect(
        tester
            .widget<ScaleTransition>(find.byType(ScaleTransition).first)
            .scale
            .value,
        closeTo(1.0, 0.01));
    expect(
        tester
            .widget<FadeTransition>(find.byType(FadeTransition).first)
            .opacity
            .value,
        closeTo(1.0, 0.01));
    expect(find.byKey(const Key('dialog-child')), findsOneWidget);
  });
}
