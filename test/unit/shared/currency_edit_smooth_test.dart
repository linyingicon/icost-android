import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// 输入弹窗出现/消失卡顿的统一修复回归：
/// 所有输入弹窗（汇率 / AA 昵称 / 备注 / 愿望 / 待办 / PIN / 通用文本 / 预算等）
/// 都不再各自写 `autofocus: true`；居中对话框由 showAppDialog 入口统一用
/// DeferredInputFocus 监听进入动画，动画结束再聚焦，避免键盘与动画同帧叠加。
void main() {
  test('全 App 输入弹窗不再各自 autofocus', () {
    final inputs = [
      'lib/features/settings/presentation/pages/currency_page.dart',
      'lib/features/aa/presentation/pages/aa_page.dart',
      'lib/features/records/presentation/pages/bills_page.dart',
      'lib/features/assets/presentation/pages/wishlist_page.dart',
      'lib/features/records/presentation/pages/record_detail_page.dart',
      'lib/features/reminders/presentation/pages/todo_page.dart',
      'lib/features/settings/presentation/pages/password_page.dart',
      'lib/shared/widgets/dialogs/dialog.dart',
    ];
    for (final f in inputs) {
      expect(File(f).readAsStringSync().contains('autofocus: true'), isFalse,
          reason: '$f 不应再有 autofocus:true，聚焦统一交给入口层');
    }
  });

  test('居中对话框入口用动画驱动的延迟聚焦，且无悬挂定时器', () {
    final dialog =
        File('lib/shared/widgets/dialogs/dialog.dart').readAsStringSync();
    final palette = File('lib/shared/theme/app_colors.dart').readAsStringSync();
    // showAppDialog 把进入动画传给统一组件
    expect(
        dialog.contains(
            'DeferredInputFocus(animation: anim, child: builder(ctx))'),
        isTrue);
    // 统一组件监听动画完成再聚焦
    expect(palette.contains('class DeferredInputFocus'), isTrue);
    expect(palette.contains('AnimationStatus.completed'), isTrue);
    expect(palette.contains('scope.nextFocus()'), isTrue);
    // 不再使用 Timer/Future.delayed，避免测试悬挂定时器
    expect(palette.contains('Timer('), isFalse);
    expect(palette.contains('Future<void>.delayed'), isFalse);
  });
}
