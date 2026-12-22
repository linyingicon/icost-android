import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:youshu_app/features/records/presentation/widgets/record_photo_field.dart';

/// 回归：凭证照片菜单的 showModalBottomSheet<String?> 必须能正常 pop String 动作标记。
/// 曾误写为 bool?，点击「拍照/从相册选择」时
/// Navigator.pop(ctx, 'camera') 抛 type 'String' is not a subtype of type 'bool?'
/// 导致弹层关不掉、选图流程中断（真机黑屏/无反应），静态分析抓不到。
void main() {
  Future<void> openMenu(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showRecordPhotoMenu(context, null, (_) {}),
            child: const Text('open-menu'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open-menu'));
    await t.pumpAndSettle();
  }

  testWidgets('点「拍照」不再抛 String/bool 类型异常', (tester) async {
    await openMenu(tester);
    expect(find.text('拍照'), findsOneWidget);

    await tester.tap(find.text('拍照'));
    await tester.pumpAndSettle();

    // 关键：不得出现 `type 'String' is not a subtype of type 'bool?'`。
    final err = tester.takeException();
    expect(
      err?.toString().contains('is not a subtype of type') ?? false,
      isFalse,
      reason: '菜单 pop 的 String 动作标记不应抛类型异常: $err',
    );
  });

  testWidgets('点「从相册选择」不再抛 String/bool 类型异常', (tester) async {
    await openMenu(tester);
    expect(find.text('从相册选择'), findsOneWidget);

    await tester.tap(find.text('从相册选择'));
    await tester.pumpAndSettle();

    final err = tester.takeException();
    expect(
      err?.toString().contains('is not a subtype of type') ?? false,
      isFalse,
      reason: '菜单 pop 的 String 动作标记不应抛类型异常: $err',
    );
  });
}
