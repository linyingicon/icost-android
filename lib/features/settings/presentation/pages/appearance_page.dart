import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

const List<List<String>> kAccents = [
  ['#3F4F7A', '黛蓝'],
  ['#34C759', '清新绿'],
  ['#FF9F0A', '活力橙'],
  ['#FF375F', '珊瑚红'],
  ['#BF5AF2', '葡萄紫'],
  ['#5AC8FA', '天空青'],
  ['#FFD60A', '暖阳黄'],
  ['#8E8E93', '浅灰'],
];

/// 外观：强调色 + 显示模式
class AppearancePage extends StatefulWidget {
  final AppController controller;
  const AppearancePage({super.key, required this.controller});

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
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
    final accent = store.state.settings.accentColor.toLowerCase();
    final theme = store.state.theme;

    return IcosPage(
      title: '外观',
      children: [
        groupTitle('主题色'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(18)),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: hexColor(accent).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(Icons.palette_outlined,
                        size: 20, color: hexColor(accent)),
                  ),
                  const SizedBox(width: 11),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('强调色'),
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: pal.label)),
                      const SizedBox(height: 2),
                      Text(tr('按钮、进度条、选中状态会同步'),
                          style:
                              TextStyle(fontSize: 10.5, color: pal.secondary)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final a in kAccents)
                    GestureDetector(
                      onTap: () {
                        store.state.settings.raw['accentColor'] = a[0];
                        widget.controller.commit();
                        _refresh();
                        showAppToast(context, '主题色已切换为${a[1]}');
                      },
                      child: Container(
                        width: 30,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: hexColor(a[0]),
                          shape: BoxShape.circle,
                          border: a[0].toLowerCase() == accent
                              ? Border.all(
                                  color: pal.label.withValues(alpha: 0.35),
                                  width: 2)
                              : null,
                        ),
                        child: a[0].toLowerCase() == accent
                            ? const Icon(Icons.check,
                                size: 15, color: Colors.white)
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        groupTitle('显示模式'),
        card([
          for (final t in [
            ['light', '浅色', '明亮清爽，适合白天', Icons.light_mode_outlined],
            ['dark', '深色', '夜间护眼模式', Icons.dark_mode_outlined],
            ['system', '跟随系统', '跟随手机外观设置', Icons.brightness_auto_outlined],
          ])
            optionRow(
              icon: t[3] as IconData,
              title: t[1] as String,
              sub: t[2] as String,
              right: theme == t[0] ? checkMark() : const SizedBox.shrink(),
              onTap: () {
                store.state.raw['theme'] = t[0];
                widget.controller.commit();
                _refresh();
              },
            ),
        ]),
      ],
    );
  }
}
