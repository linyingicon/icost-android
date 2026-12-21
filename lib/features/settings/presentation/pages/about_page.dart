import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/app_install.dart';
import 'package:youshu_app/features/settings/presentation/pages/check_update_page.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 关于有数：检查更新、版本说明、清空数据
class AboutPage extends StatefulWidget {
  final AppController controller;
  const AboutPage({super.key, required this.controller});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    AppInstaller.appVersion().then((v) {
      if (!mounted || v == null) return;
      final name = '${v['name'] ?? ''}';
      final code = v['code'];
      if (name.isNotEmpty) {
        setState(
            () => _version = code is num ? '$name (${code.toInt()})' : name);
      }
    });
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '关于有数',
      children: [
        const SizedBox(height: 18),
        Center(
          child: Column(
            children: [
              Container(
                width: 84,
                height: 84,
                decoration:
                    BoxDecoration(borderRadius: BorderRadius.circular(20)),
                clipBehavior: Clip.antiAlias,
                child: Image.asset('assets/icons/logo_app.webp',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                          color: pal.blueSoft,
                          child: Icon(Icons.savings_outlined,
                              size: 40, color: pal.tint),
                        )),
              ),
              const SizedBox(height: 12),
              Text(tr('有数'),
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
              const SizedBox(height: 4),
              Text(_version.isEmpty ? 'Flutter 版' : 'v$_version · Flutter 版',
                  style: TextStyle(fontSize: 11, color: pal.secondary)),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 26),
                child: Text(
                  '简洁高效的个人记账应用。\n数据仅存本机，不上传服务器。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 11.5, height: 1.75, color: pal.secondary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        groupTitle('更新'),
        card([
          optionRow(
            icon: Icons.system_update_alt,
            title: '检查更新',
            right: Icon(Icons.chevron_right, size: 18, color: pal.chevron),
            onTap: () => _push(CheckUpdatePage(controller: widget.controller)),
          ),
          optionRow(
            icon: Icons.autorenew,
            title: '启动时检查更新',
            sub: widget.controller.autoCheckUpdateEnabled
                ? '每天首次打开检查一次，有新版会提示'
                : '已关闭，仍可点上方「检查更新」手动查',
            right: icosSwitch(widget.controller.autoCheckUpdateEnabled, (v) {
              widget.controller.setAutoCheckUpdate(v);
              setState(() {});
            }),
            onTap: () {
              final on = !widget.controller.autoCheckUpdateEnabled;
              widget.controller.setAutoCheckUpdate(on);
              setState(() {});
            },
          ),
        ]),
        const SizedBox(height: 14),
        groupTitle('数据'),
        card([
          optionRow(
            title: '清空所有数据',
            titleColor: pal.red,
            iconColor: pal.red,
            right: Icon(Icons.expand_more, size: 16, color: pal.chevron),
            onTap: () async {
              final ok = await askConfirm(
                  context, '清空所有数据', '将删除本机全部账单、账户、预算、标签、存钱计划与设置，且无法恢复。',
                  okText: '重置');
              if (ok != true) return;
              await widget.controller.resetAll();
              if (!context.mounted) return;
              showAppToast(context, '已清空所有数据');
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
        ]),
        const SizedBox(height: 18),
      ],
    );
  }
}
