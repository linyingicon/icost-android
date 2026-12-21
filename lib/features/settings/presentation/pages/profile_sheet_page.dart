import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

/// 个人资料：头像卡 + 昵称 / 签名 / 检查更新
class ProfileSheetPage extends StatefulWidget {
  final AppController controller;
  const ProfileSheetPage({super.key, required this.controller});

  @override
  State<ProfileSheetPage> createState() => _ProfileSheetPageState();
}

class _ProfileSheetPageState extends State<ProfileSheetPage> {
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
    final name = store.accountDisplayName();
    final sign = store.state.profile.signature.isEmpty
        ? '让每一笔都有迹可循'
        : store.state.profile.signature;
    final recs = store.currentLedgerRecords();
    final days = {
      for (final r in recs)
        r.date.length >= 10 ? r.date.substring(0, 10) : r.date
    };
    final streak = _streak(days);

    return IcosPage(
      title: '个人资料',
      children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(20)),
          child: Column(
            children: [
              userAvatar(56, imagePath: store.state.profile.avatarPath),
              const SizedBox(height: 10),
              Text(name,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
              const SizedBox(height: 4),
              Text(sign,
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              const SizedBox(height: 16),
              Row(
                children: [
                  _stat('${days.length}', '记账天数'),
                  _divider(),
                  _stat('$streak', '连续天数'),
                  _divider(),
                  _stat('${recs.length}', '总笔数'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        card([
          optionRow(
            iconAsset: 'assets/icons/ui_avatar.webp',
            title: '修改昵称',
            right: Text(name,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () async {
              final v = await askText(context, '修改昵称', name, maxLength: 12);
              if (v == null || v.trim().isEmpty) return;
              store.state.profile.raw['name'] = v.trim();
              widget.controller.commit();
              _refresh();
            },
          ),
          optionRow(
            icon: Icons.info_outline,
            title: '版本信息',
            sub: '离线版 · 当前版本 v1.6.5',
            right: const SizedBox(width: 0),
            // 离线版无在线更新能力：改为只读信息行，不做点了只弹 toast 的假按钮
          ),
        ]),
      ],
    );
  }

  int _streak(Set<String> days) {
    var d = DateTime.now();
    String key(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    if (!days.contains(key(d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(key(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  Widget _stat(String v, String k) => Expanded(
        child: Column(
          children: [
            Text(v,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: pal.label)),
            const SizedBox(height: 2),
            Text(k, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          ],
        ),
      );

  Widget _divider() => Container(width: 0.5, height: 22, color: pal.separator);
}
