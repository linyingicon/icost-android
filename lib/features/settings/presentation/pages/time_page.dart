import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 时间设置：记账精度 + 每周起始日
class TimePage extends StatefulWidget {
  final AppController controller;
  const TimePage({super.key, required this.controller});

  @override
  State<TimePage> createState() => _TimePageState();
}

class _TimePageState extends State<TimePage> {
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
    final st = store.state.settings;
    final minute = st.precisionMinute;
    final weekStart = st.weekStart;

    return IcosPage(
      title: '时间设置',
      children: [
        card([
          optionRow(
            icon: Icons.schedule,
            title: '记账时间精确到分钟',
            sub: minute ? '记录具体时分' : '关闭后仅记录日期',
            right: icosSwitch(minute, (v) {
              store.state.settings.raw['precisionMinute'] = v;
              widget.controller.commit();
              _refresh();
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 4, 13, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('每周开始于'),
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final w in [
                      [1, '周一'],
                      [0, '周日'],
                    ]) ...[
                      GestureDetector(
                        onTap: () {
                          store.state.settings.raw['weekStart'] = w[0];
                          widget.controller.commit();
                          _refresh();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 18, vertical: 8),
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            color: weekStart == w[0] ? pal.tint : pal.bg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('${w[1]}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: weekStart == w[0]
                                    ? Colors.white
                                    : pal.label,
                              )),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ]),
        fieldHint('只影响统计里的「本周」口径，历史账单不会被改动。'),
      ],
    );
  }
}
