import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/app/app_shell.dart';
import 'package:youshu_app/features/analytics/presentation/pages/charts_page.dart';
import 'package:youshu_app/shared/widgets/visible_tab.dart';

/// 模拟 controller 广播源
class _Bus extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _Probe extends StatefulWidget {
  final _Bus bus;
  final ValueNotifier<int> builds;
  const _Probe({super.key, required this.bus, required this.builds});

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with VisibleTabMixin<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.bus.addListener(_onBus);
  }

  @override
  void dispose() {
    widget.bus.removeListener(_onBus);
    super.dispose();
  }

  void _onBus() => refreshIfVisible();

  @override
  Widget build(BuildContext context) {
    widget.builds.value++;
    return Text('probe-${Visibility.of(context)}');
  }
}

/// 承载 IndexedStack 与可切换 index 的宿主
class _Host extends StatefulWidget {
  final _Bus bus;
  final ValueNotifier<int> b0;
  final ValueNotifier<int> b1;
  final GlobalKey<_ProbeState> k0;
  final GlobalKey<_ProbeState> k1;
  const _Host({
    required this.bus,
    required this.b0,
    required this.b1,
    required this.k0,
    required this.k1,
  });

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _idx = 0;
  void switchTo(int i) => setState(() => _idx = i);

  @override
  Widget build(BuildContext context) => IndexedStack(
        index: _idx,
        children: [
          _Probe(key: widget.k0, bus: widget.bus, builds: widget.b0),
          _Probe(key: widget.k1, bus: widget.bus, builds: widget.b1),
        ],
      );
}

AppController _controller() {
  final data = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(data));
  return c;
}

void main() {
  testWidgets('全局广播只重建可见页，隐藏页跳过并在切回时补刷新', (tester) async {
    final bus = _Bus();
    final b0 = ValueNotifier<int>(0);
    final b1 = ValueNotifier<int>(0);
    final k0 = GlobalKey<_ProbeState>();
    final k1 = GlobalKey<_ProbeState>();

    await tester.pumpWidget(
        MaterialApp(home: _Host(bus: bus, b0: b0, b1: b1, k0: k0, k1: k1)));
    await tester.pump();

    // 首帧：两页各 build 一次；tab0 可见、tab1 隐藏
    expect(b0.value, 1);
    expect(b1.value, 1);
    expect(k0.currentState!.tabVisible, isTrue);
    expect(k1.currentState!.tabVisible, isFalse);

    // 广播：仅可见页 tab0 重建，隐藏页 tab1 跳过并打脏标记
    bus.ping();
    await tester.pump();
    await tester.pump();
    expect(b0.value, greaterThan(1), reason: '可见页应响应广播刷新');
    expect(b1.value, 1, reason: '隐藏页不应因广播重建');
    expect(k1.currentState!.hasPendingRefresh, isTrue, reason: '隐藏页应打脏标记');

    // 切到 tab1：变可见后补一次刷新，且脏标记清除
    final host = tester.state<_HostState>(find.byType(_Host));
    host.switchTo(1);
    await tester.pump();
    await tester.pump();
    expect(b1.value, greaterThan(1), reason: '切回可见后隐藏页应补刷新');
    expect(k1.currentState!.tabVisible, isTrue);
    expect(k1.currentState!.hasPendingRefresh, isFalse);
  });

  testWidgets('AppShell 普通写盘广播复用主 Tab 页实例，不重建整棵页面树', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    final c = _controller();
    // 直接以图表页为当前页，确保 ChartsPage widget 在元素树中
    await tester.pumpWidget(
        MaterialApp(home: AppShell(controller: c, initialIndex: 3)));
    await tester.pump(const Duration(milliseconds: 220));

    expect(find.byType(ChartsPage), findsOneWidget);
    final before = tester.element(find.byType(ChartsPage)).widget;
    // 普通记账类写操作：只 notifyListeners，不替换 controller
    c.commit();
    await tester.pump();
    await tester.pump();

    final after = tester.element(find.byType(ChartsPage)).widget;
    expect(identical(before, after), isTrue,
        reason: 'controller 未替换时页面 widget 实例应被复用');
    expect(tester.takeException(), isNull);
  });
}
