import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 语言：简体 / 繁体 / English
class LanguagePage extends StatefulWidget {
  final AppController controller;
  const LanguagePage({super.key, required this.controller});

  @override
  State<LanguagePage> createState() => _LanguagePageState();
}

class _LanguagePageState extends State<LanguagePage> {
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
    final cur = store.state.settings.language;
    const items = [
      ['zh-Hans', '简体中文', '文'],
      ['zh-Hant', '繁體中文', '繁'],
      ['en', 'English', 'A'],
    ];

    return IcosPage(
      title: '语言',
      children: [
        card([
          for (final it in items)
            optionRow(
              iconChild: Text(it[2],
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: pal.tint)),
              title: it[1],
              sub: cur == it[0] ? '当前语言' : '点击切换',
              right: cur == it[0] ? checkMark() : null,
              onTap: () {
                store.state.settings.raw['language'] = it[0];
                widget.controller.commit();
                _refresh();
                showAppToast(context, '已切换为${it[1]}');
              },
            ),
        ]),
      ],
    );
  }
}
