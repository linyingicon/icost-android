import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/finance_center/data/home_widget_bridge.dart';
import 'package:youshu_app/features/finance_center/presentation/widgets/fin_common.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';

import 'quick_entry_page.dart';

/// 桌面小组件与快捷记账：小组件内容预览、隐私遮罩开关（默认开启，锁屏 / 桌面
/// 不泄露金额）、立即刷新小组件、快捷收入 / 支出入口与使用说明。
class WidgetSettingsPage extends StatefulWidget {
  final AppController controller;
  const WidgetSettingsPage({super.key, required this.controller});

  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage> {
  bool _privacy = true;

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const SizedBox.shrink();
    _privacy = HomeWidgetBridge.privacyEnabled(store);
    final snap = HomeWidgetBridge.buildSnapshot(store);

    return IcosPage(
      title: '桌面小组件',
      children: [
        const SizedBox(height: 2),
        finCard(
          title: '小组件预览',
          subtitle: 'Android 桌面 4×2 小组件展示今日支出、本月支出与账户余额',
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: pal.surfaceAlt,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        size: 16, color: pal.tint),
                    const SizedBox(width: 6),
                    Text('有数 · 今日速览',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: pal.secondary)),
                    const Spacer(),
                    if (_privacy) finBadge('隐私遮罩已开启', color: pal.green),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _metric('今日支出', '${snap['todayExpenseText']}', pal.red),
                    ),
                    Expanded(
                      child: _metric('本月支出', '${snap['monthExpenseText']}', pal.orange),
                    ),
                    Expanded(
                      child: _metric('账户余额', '${snap['balanceText']}', pal.tint),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _quickBtn('记一笔支出', pal.red, () => _quick('expense')),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _quickBtn('记一笔收入', pal.green, () => _quick('income')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        finCard(
          title: '隐私与安全',
          subtitle: '确保锁屏和桌面不泄露敏感信息',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('隐私遮罩（金额显示为 ****）',
                            style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(
                          '默认开启。开启后不向桌面推送任何真实金额，锁屏与桌面只显示 ****；'
                          '关闭后桌面小组件将显示真实金额，请自行评估他人看到手机屏幕的风险。',
                          style: TextStyle(
                              fontSize: 11.5, color: pal.secondary, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  icosSwitch(_privacy, (v) async {
                    if (!v) {
                      final ok = await appConfirm(
                          context,
                          '关闭隐私遮罩',
                          '关闭后，桌面小组件将直接显示今日支出、本月支出与账户余额的真实金额。'
                              '如果手机可能被他人看到或出现在锁屏上，建议保持开启。确定关闭吗？');
                      if (ok != true) return;
                    }
                    store.state.settings.raw['widgetPrivacy'] = v;
                    widget.controller.commit();
                    await HomeWidgetBridge.update(store);
                    if (!context.mounted) return;
                    setState(() => _privacy = v);
                    showAppToast(context, v ? '隐私遮罩已开启' : '隐私遮罩已关闭');
                  }),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _privacy
                    ? '当前桌面小组件展示：**** · 不泄露金额。'
                    : '当前桌面小组件展示真实金额，请注意屏幕隐私。',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _privacy ? pal.green : pal.orange),
              ),
            ],
          ),
        ),
        finCard(
          title: '快捷记账入口',
          subtitle: '桌面小组件按钮 / 长按应用图标快捷方式 / 本页按钮，都会直接打开展开录入页',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _quickBtn('快速记支出', pal.red, () => _quick('expense')),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _quickBtn('快速记收入', pal.green, () => _quick('income')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 42,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await HomeWidgetBridge.update(store);
                    if (context.mounted) {
                      showAppToast(context, '已刷新桌面小组件数据（Android 桌面生效）');
                    }
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(tr('立即刷新小组件数据')),
                ),
              ),
            ],
          ),
        ),
        finCard(
          title: '使用说明',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _step('1', '在 Android 桌面长按空白处 → 选择「小组件 / 微件」→ 找到「有数」→ 拖到桌面。'),
              _step('2', '小组件可展示今日支出、本月支出、账户余额，并提供「记支出 / 记收入」快捷按钮。'),
              _step('3', '长按「有数」应用图标，也可直接选择「记一笔支出 / 记一笔收入」快捷方式。'),
              _step('4', '每次记账、导入或回到 App 后，小组件数据会自动刷新；也可在上方手动刷新。'),
              const SizedBox(height: 6),
              finNote('锁屏与桌面隐私：默认开启隐私遮罩，桌面与锁屏只显示 ****，不显示任何真实金额；'
                  '应用内的应用锁、隐藏金额开关与桌面遮罩相互独立、同时生效。'),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 30),
          child: Text(
            tr('桌面小组件依赖 Android 原生 AppWidget，iOS 与 Web 端不支持；在非 Android 环境点击快捷入口仍可正常记账。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _metric(String label, String value, Color c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          const SizedBox(height: 2),
          Text(value,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w700, color: c),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      );

  Widget _quickBtn(String label, Color c, VoidCallback onTap) => Pressable(
        onTap: onTap,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: c)),
        ),
      );

  Widget _step(String no, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.only(top: 1),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pal.tint.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Text(no,
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: pal.tint)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 12.5, color: pal.label, height: 1.55)),
            ),
          ],
        ),
      );

  void _quick(String type) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => QuickEntryPage(
        controller: widget.controller,
        initialType: type,
      ),
    ));
  }
}