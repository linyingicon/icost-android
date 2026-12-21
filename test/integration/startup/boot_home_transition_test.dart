import 'dart:convert';
import 'dart:io';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class TestApp extends StatelessWidget {
  const TestApp({super.key, required this.ready, required this.stableHome});
  final bool ready;
  final bool stableHome;

  @override
  Widget build(BuildContext context) {
    final content = ready ? const Text('READY') : const Text('LOADING');
    return LiquidGlassWidgets.wrap(
      theme: const GlassThemeData.ios26(),
      adaptiveQuality: true,
      brightnessResolver: (_) => Brightness.light,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: stableHome ? _LiveHome(ready: ready) : content,
      ),
    );
  }
}

final navigatorKey = GlobalKey<NavigatorState>();

class _LiveHome extends StatelessWidget {
  const _LiveHome({required this.ready});
  final bool ready;
  @override
  Widget build(BuildContext context) => Text(ready ? 'READY' : 'LOADING');
}

void main() {
  testWidgets('actual AppShell replaces boot screen with sample data',
      (tester) async {
    final state =
        jsonDecode(File('assets/sample_state.json').readAsStringSync())
            as Map<String, dynamic>;
    final controller = AppController();
    controller.replaceState(IcostState.fromJson(state));
    final key = GlobalKey<NavigatorState>();
    Widget app(bool ready) => LiquidGlassWidgets.wrap(
          theme: const GlassThemeData.ios26(),
          adaptiveQuality: true,
          brightnessResolver: (_) => Brightness.light,
          child: MaterialApp(
              navigatorKey: key,
              home: ready
                  ? AppShell(controller: controller, initialIndex: 0)
                  : const Scaffold(body: Text('BOOT_SCREEN'))),
        );
    await tester.pumpWidget(app(false));
    expect(find.text('BOOT_SCREEN'), findsOneWidget);
    await tester.pumpWidget(app(true));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('BOOT_SCREEN'), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('MaterialApp home updates after loading', (tester) async {
    await tester.pumpWidget(const TestApp(ready: false, stableHome: false));
    expect(find.text('LOADING'), findsOneWidget);
    await tester.pumpWidget(const TestApp(ready: true, stableHome: false));
    await tester.pump();
    expect(find.text('READY'), findsOneWidget);
    expect(find.text('LOADING'), findsNothing);
  });
}
