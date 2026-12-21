import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/automation/presentation/pages/recurring_page.dart';

/// 更多记账设置：分期与周期已拆成两个独立列表，不再共用同一张卡片（深链兼容页）。
class MoreBookingPage extends StatefulWidget {
  final AppController controller;
  const MoreBookingPage({super.key, required this.controller});

  @override
  State<MoreBookingPage> createState() => _MoreBookingPageState();
}

class _MoreBookingPageState extends State<MoreBookingPage> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final periodic = store.state.periodic
        .where((p) => p['enabled'] == true && p['archived'] != true)
        .length;
    final bills =
        store.state.periodicBills.where((p) => p['enabled'] != false).length;

    return IcosPage(
      title: '更多记账设置',
      children: [
        groupTitle('分期管理'),
        card([
          optionRow(
            icon: Icons.credit_card,
            title: '分期管理',
            right: Text('$periodic 项',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _push(RecurringPage(controller: widget.controller)),
          ),
        ]),
        groupTitle('周期管理'),
        card([
          optionRow(
            icon: Icons.autorenew,
            title: '周期管理',
            right: Text('$bills 项',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _push(RecurringPage(
                controller: widget.controller, initialKind: 'bill')),
          ),
        ]),
      ],
    );
  }
}
