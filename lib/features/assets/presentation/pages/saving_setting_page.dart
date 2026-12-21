import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';

/// 存钱设置：功能总开关（关闭后底部不显示存钱标签）
class SavingSettingPage extends StatefulWidget {
  final AppController controller;
  const SavingSettingPage({super.key, required this.controller});

  @override
  State<SavingSettingPage> createState() => _SavingSettingPageState();
}

class _SavingSettingPageState extends State<SavingSettingPage> {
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

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final on = store.state.settings.savingEnabled;

    return IcosPage(
      title: '存钱设置',
      children: [
        card([
          settingRow(
            icon: Icons.savings_outlined,
            label: '存钱功能',
            toggle: icosSwitch(on, (v) {
              store.state.settings.raw['savingEnabled'] = v;
              widget.controller.commit();
              _refresh();
            }),
          ),
        ]),
        fieldHint('关闭后底部不显示存钱标签，已有存钱计划与记录会保留。'),
      ],
    );
  }
}
