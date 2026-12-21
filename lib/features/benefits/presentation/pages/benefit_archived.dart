part of 'benefit_pages.dart';

// ─────────────────────────── 已归档券包 ───────────────────────────

/// 归档只隐藏入口，账单、余额与回本数据全部保留；可随时恢复回主列表。
class ArchivedBenefitsPage extends StatefulWidget {
  final AppController controller;
  const ArchivedBenefitsPage({super.key, required this.controller});

  @override
  State<ArchivedBenefitsPage> createState() => _ArchivedBenefitsPageState();
}

class _ArchivedBenefitsPageState extends State<ArchivedBenefitsPage> {
  Store get store => widget.controller.store!;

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

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _restore(BenefitPkg p) async {
    final ok = await appConfirm(
        context, '恢复「${p.name}」？', '恢复后券包会回到「权益使用」列表；历史账单与回本数据保持不变。',
        okText: '恢复', cancelText: '取消');
    if (ok != true || !mounted) return;
    store.setBenefitArchived(p.id, false);
    // 必须走 commit：setBenefitArchived 只改内存，直接 notifyListeners 只刷 UI
    // 不落盘 —— 若这是最后一步操作，重启后恢复会丢失。
    widget.controller.commit();
    showAppToast(context, '已恢复到权益使用列表');
  }

  void _openDetail(String id) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          BenefitDetailPage(controller: widget.controller, pkgId: id),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final list = store.archivedBenefitPackages;
    return IcosPage(
      title: '已归档券包',
      children: [
        Text(tr('券全部用完后会自动归档，从主列表移出。这里可以查看或恢复，数据一直保留。'),
            style:
                TextStyle(fontSize: 11.5, color: pal.secondary, height: 1.5)),
        const SizedBox(height: 12),
        if (list.isEmpty)
          emptyState(
              icon: Icons.archive_outlined,
              title: '没有归档的券包',
              text: '券用完后会自动归档到这里')
        else
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(kRadiusCard),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < list.length; i++) ...[
                  if (i > 0)
                    Divider(height: 1, indent: 16, color: pal.separator),
                  ListTile(
                    leading: icoGlyph(list[i].icon, size: 34),
                    title: Text(list[i].name,
                        style: TextStyle(fontSize: 14, color: pal.label)),
                    subtitle: Text(
                        '已用 ${store.benefitUsedCount(list[i].id)}/${fmtMoney(list[i].total, decimals: 0)} 张 · 净赚 ¥${fmtMoney(store.benefitNet(list[i].id))}',
                        style: TextStyle(fontSize: 11, color: pal.secondary)),
                    trailing: TextButton(
                      onPressed: () => _restore(list[i]),
                      style: TextButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                      child: Text(tr('恢复'),
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: pal.tint)),
                    ),
                    onTap: () => _openDetail(list[i].id),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
