part of 'record_detail_page.dart';

/// 详情页原地改分类：一级网格 + 二级面板（对齐记账页 renderCats）
class _CategorySheet extends StatefulWidget {
  final Store store;
  final String type;
  final String currentId;
  const _CategorySheet(
      {required this.store, required this.type, required this.currentId});

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    final cur = store.category(widget.currentId);
    _expanded = cur?.parentId;
  }

  String? _expanded;

  Color _colorOf(String hex) => parseHexColor(hex, fallback: 0x1677FF);

  List<Category> get _parents => store.state.categories
      .where((c) => c.parentId == null && c.type == widget.type)
      .toList();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(tr('选择分类'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('取消'))),
              ],
            ),
            if (_parents.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(tr('暂无可选分类'),
                    style: TextStyle(fontSize: 13, color: pal.secondary)),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 12,
              children: [for (final c in _parents) _parentTile(c)],
            ),
            if (_expanded != null) ...[
              const SizedBox(height: 12),
              _subPanel(_expanded!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _parentTile(Category c) {
    final kids =
        store.state.categories.where((k) => k.parentId == c.id).toList();
    final on = c.id == effectiveParent();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (kids.isEmpty) {
          Navigator.pop(context, c.id);
        } else {
          setState(() => _expanded = _expanded == c.id ? null : c.id);
        }
      },
      child: SizedBox(
        width: 62,
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: on
                    ? pal.tint.withValues(alpha: 0.20)
                    : _colorOf(c.color).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
                border: on ? Border.all(color: pal.tint, width: 1.6) : null,
              ),
              child: Center(child: icoGlyph(c.icon, size: 23)),
            ),
            const SizedBox(height: 4),
            Text(c.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5,
                    color: on ? pal.tint : pal.secondary,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }

  String? effectiveParent() {
    final cur = store.category(widget.currentId);
    if (cur == null) return _expanded;
    return cur.parentId ?? cur.id;
  }

  Widget _subPanel(String parentId) {
    final parent = store.category(parentId);
    if (parent == null) return const SizedBox.shrink();
    final kids =
        store.state.categories.where((k) => k.parentId == parentId).toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration:
          BoxDecoration(color: pal.bg, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${parent.name} · 二级分类',
              style: TextStyle(fontSize: 12.5, color: pal.secondary)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 10,
            children: [
              _subTile(parent.id, '全部', parent.icon, parent.color),
              for (final k in kids) _subTile(k.id, k.name, k.icon, k.color),
            ],
          ),
        ],
      ),
    );
  }

  Widget _subTile(String id, String name, String icon, String color) {
    final on = id == widget.currentId;
    return GestureDetector(
      onTap: () => Navigator.pop(context, id),
      child: SizedBox(
        width: 58,
        child: Column(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on
                    ? pal.tint.withValues(alpha: 0.20)
                    : _colorOf(color).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: on ? Border.all(color: pal.tint, width: 1.6) : null,
              ),
              child: Center(child: icoGlyph(icon, size: 22)),
            ),
            const SizedBox(height: 4),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5,
                    color: on ? pal.tint : pal.secondary,
                    fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

/// 详情页原地改账户：普通单选 / 转账分别选出账与入账
class _AccountSheet extends StatefulWidget {
  final Store store;
  final String type;
  final String accountId;
  final String? toAccountId;
  final String ledger;
  const _AccountSheet({
    required this.store,
    required this.type,
    required this.accountId,
    required this.toAccountId,
    required this.ledger,
  });

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  Store get store => widget.store;
  late String _accId;
  late String _toId;
  int _seg = 0; // 转账时 0=出账 1=入账

  @override
  void initState() {
    super.initState();
    _accId = widget.accountId;
    _toId = widget.toAccountId ?? '';
  }

  bool get _isTransfer => widget.type == 'transfer';

  List<Account> get _list {
    final st = store.state.settings;
    final showHidden = st.showHiddenInEditor;
    return store.state.accounts
        .where((a) =>
            (showHidden || !a.hidden) &&
            (showHidden || a.selectable) &&
            store.accountInLedger(a, widget.ledger) &&
            a.type != 'rc' &&
            a.type != 'receivable' &&
            a.type != 'payable')
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  }

  bool get _canDone =>
      !_isTransfer || (_accId.isNotEmpty && _toId.isNotEmpty && _accId != _toId);

  void _done() {
    if (!_canDone) return;
    Navigator.pop(context, {'accountId': _accId, 'toAccountId': _toId});
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final assetsOn = store.state.settings.assetsEnabled;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Text(tr('选择账户'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const Spacer(),
                Container(
                  decoration: BoxDecoration(
                    color: _canDone
                        ? pal.tint.withValues(alpha: 0.12)
                        : pal.surfaceAlt,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: TextButton(
                    onPressed: _canDone ? _done : null,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(tr('完成'),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _canDone ? pal.tint : pal.tertiary)),
                  ),
                ),
              ],
            ),
          ),
          if (_isTransfer)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  Expanded(
                      child: _segChip(
                          0, '出账', store.account(_accId)?.displayName ?? '无')),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _segChip(
                          1, '入账', store.account(_toId)?.displayName ?? '无')),
                ],
              ),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              children: [
                if (!assetsOn)
                  AccountPickTile(
                    title: Text('不选择账户',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: pickerAccountNameStyle),
                    leading: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.surfaceAlt,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.wallet_outlined,
                          size: 20, color: pal.secondary),
                    ),
                    selected: _currentId().isEmpty,
                    onTap: () {
                      setState(() {
                        if (_isTransfer && _seg == 1) {
                          _toId = '';
                        } else {
                          _accId = '';
                        }
                      });
                      if (!_isTransfer) _done();
                    },
                  ),
                if (assetsOn && list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                    child: Text(tr('还没有可用账户，请先在「资产」中添加账户'),
                        style: TextStyle(fontSize: 13, color: pal.secondary)),
                  ),
                for (var i = 0; i < list.length; i++)
                  Builder(builder: (_) {
                    final a = list[i];
                    return AccountPickTile(
                      leading: accountTypeIcon(a.type, a.icon, size: 36),
                      title: AccountNameText(
                        account: a,
                        style: pickerAccountNameStyle.copyWith(fontSize: 14),
                      ),
                      subtitle:
                          '${accountTypeLabel(a.type)} · ${a.subs.isEmpty ? '' : a.subs.first.code} ${fmtMoney(store.accTotalIn(a))}',
                      selected: _currentId() == a.id,
                      showTopDivider: !assetsOn || i > 0,
                      onTap: () {
                        setState(() {
                          if (_isTransfer && _seg == 1) {
                            _toId = a.id;
                          } else {
                            _accId = a.id;
                          }
                        });
                        if (!_isTransfer) _done();
                      },
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _currentId() => _isTransfer && _seg == 1 ? _toId : _accId;

  /// 转账出账 / 入账双标签：上下两行分别显示「出账/入账」与账户名，
  /// 避免把「出账：」前缀和长银行名挤在同一行里被省略号截断。
  Widget _segChip(int seg, String label, String accountName) {
    final on = _seg == seg;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _seg = seg),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on ? pal.tint.withValues(alpha: 0.10) : pal.surfaceAlt,
          borderRadius: BorderRadius.circular(10),
          border: on
              ? Border.all(color: pal.tint.withValues(alpha: 0.32), width: 1)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                maxLines: 1,
                style: TextStyle(
                    fontSize: 11,
                    color: on ? pal.tint : pal.tertiary)),
            const SizedBox(height: 2),
            Text(accountName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    color: on ? pal.tint : pal.secondary,
                    fontWeight: on ? FontWeight.w600 : FontWeight.normal)),
          ],
        ),
      ),
    );
  }
}

/// 详情页原地改标签：多选
class _TagSheet extends StatefulWidget {
  final Store store;
  final List<String> tagIds;
  const _TagSheet({required this.store, required this.tagIds});

  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  late List<String> _picked;

  @override
  void initState() {
    super.initState();
    _picked = List<String>.from(widget.tagIds);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Text(tr('选择标签'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: pal.label)),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context, _picked),
                    child: Text(tr('完成'))),
              ],
            ),
          ),
          if (widget.store.state.tags.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tr('还没有标签，请先在「我的 → 标签管理」里创建'),
                  style: TextStyle(color: pal.secondary, fontSize: 13)),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final t in widget.store.state.tags)
                  Builder(builder: (_) {
                    final ch = Store.channelOfTagName(t.name);
                    return pickRow(
                      iconChild:
                          tagIcon(t.color, size: 30, radius: 9, iconSize: 17),
                      title: t.name,
                      sub: ch.isEmpty ? null : '支付渠道标签',
                      selected: _picked.contains(t.id),
                      onTap: () => setState(() {
                        if (_picked.contains(t.id)) {
                          _picked.remove(t.id);
                        } else {
                          // 渠道标签互斥：选一个渠道就清掉其它渠道标签
                          if (ch.isNotEmpty) {
                            final chIds = widget.store.channelTagIds();
                            _picked.removeWhere((id) => chIds.contains(id));
                          }
                          _picked.add(t.id);
                        }
                      }),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
