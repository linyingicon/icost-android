import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/import_export/presentation/pages/data_center_page.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/health_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/language_page.dart';
import 'package:youshu_app/features/settings/presentation/pages/time_page.dart';

/// 数据与系统：低频系统设置的收纳页（对齐 Web openGroupListPage）
class SystemPage extends StatefulWidget {
  final AppController controller;
  const SystemPage({super.key, required this.controller});

  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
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
    final st = store.state.settings;

    return IcosPage(
      title: '数据与系统',
      children: [
        card([
          optionRow(
            icon: Icons.shield_outlined,
            title: '数据体检',
            right: Text(
              () {
                final issues = store.healthCheck();
                return issues.isEmpty ? '正常' : '${issues.length} 项待处理';
              }(),
              style: TextStyle(fontSize: 11.5, color: pal.secondary),
            ),
            onTap: () => _push(HealthPage(controller: widget.controller)),
          ),
          optionRow(
            icon: Icons.archive_outlined,
            title: '导入 / 导出中心',
            right: Text('${store.state.records.length} 条记录',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _push(DataCenterPage(controller: widget.controller)),
          ),
          optionRow(
            icon: Icons.translate,
            title: '语言',
            right: Text(st.language == 'zh-Hant' ? '繁體中文' : '简体中文',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _push(LanguagePage(controller: widget.controller)),
          ),
          optionRow(
            icon: Icons.schedule,
            title: '时间设置',
            right: Text(st.precisionMinute ? '精确到分钟' : '仅日期',
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _push(TimePage(controller: widget.controller)),
          ),
        ]),
      ],
    );
  }
}
