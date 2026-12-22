part of 'accounts_page.dart';

/// 选择账户类型：对齐原版 App「选择类型」页
/// 分组标题 + 白色圆角卡片，每行是圆形图标 + 名称 + ›
class AccountTypePicker extends StatefulWidget {
  const AccountTypePicker({super.key, required this.controller});

  final AppController controller;

  /// 全部预设账户类型的图标，供 App 启动空闲预热用。
  /// 类型选择页一次展示几十个品牌图标，首次打开若现场解码会掉帧卡顿。
  static List<String> get presetIcons => [
        for (final g in _AccountTypePickerState.groups)
          for (final item in g.$3) item.$2,
      ];

  @override
  State<AccountTypePicker> createState() => _AccountTypePickerState();
}

class _AccountTypePickerState extends State<AccountTypePicker> {
  static const _app = 'assets/icons/';

  static final groups =
      <(String type, String title, List<(String name, String icon)>)>[
    (
      'fund',
      '资金账户',
      [
        ('现金钱包', 'svg:pocket'),
        ('储蓄卡', 'svg:card'),
        ('支付宝', '${_app}app_alipay.webp'),
        ('余额宝', '${_app}app_yuebao.webp'),
        ('余利宝', '${_app}app_yulibao.webp'),
        ('小荷包', 'svg:pocket'),
        ('蚂蚁财富', '${_app}app_mayicaiwu.webp'),
        ('微信钱包', '${_app}app_wechat.webp'),
        ('微信零钱通', '${_app}app_wechat.webp'),
        ('腾讯理财通', '${_app}app_licaitong.webp'),
        ('QQ 钱包', '${_app}app_qq.webp'),
        ('抖音钱包', '${_app}app_douyin.webp'),
        ('多多钱包', '${_app}app_pinduoduo.webp'),
        ('美团钱包', '${_app}app_meituan.webp'),
        ('饿了么钱包', 'svg:meal'),
        ('飞猪钱包', '${_app}app_feizhu.webp'),
        ('澳门钱包', '${_app}app_mpay.webp'),
        ('数字人民币', '${_app}app_ecny.webp'),
        ('京东金融', '${_app}app_jdjr.webp'),
        ('京东小金库', '${_app}app_xiaojinku.webp'),
        ('云闪付', '${_app}app_yunshanfu.webp'),
        ('LINE Pay', '${_app}app_linepay.webp'),
        ('PayPay', '${_app}app_paypay.webp'),
        ('PayPal', '${_app}app_paypal.webp'),
        ('PayMe', '${_app}app_payme.webp'),
        ('Paga', '${_app}app_paga.webp'),
        ('Chipper Cash', '${_app}app_chipper.webp'),
        ('YouTrip', '${_app}app_youtrip.webp'),
        ('TNG eWallet', '${_app}app_tng.webp'),
        ('UseTimon', '${_app}app_timon.webp'),
        ('公积金', 'svg:home'),
        ('医保卡', 'svg:medical'),
        ('养老金', 'svg:pension'),
        ('存折', 'svg:passbook'),
        ('其他资产', 'svg:asset'),
      ]
    ),
    (
      'credit',
      '信用账户',
      [
        ('信用卡', 'svg:card'),
        ('贷款', 'svg:loan'),
        ('蚂蚁花呗', '${_app}app_huabei.webp'),
        ('京东白条', '${_app}app_baitiao.webp'),
        ('京东金条', '${_app}app_jintiao.webp'),
        ('借呗', '${_app}app_jiebei.webp'),
        ('微粒贷', '${_app}app_weili.webp'),
        ('美团借钱', '${_app}app_meituan.webp'),
        ('美团月付', '${_app}app_meituan.webp'),
        ('抖音月付', '${_app}app_douyin.webp'),
        ('微信分付', '${_app}app_fenfu.webp'),
        ('备用金', '${_app}app_beiyongjin.webp'),
        ('亲情账户', 'svg:family'),
        ('其他信用', 'svg:card'),
      ]
    ),
    (
      'recharge',
      '充值账户',
      [
        // 交通卡点击进入品牌列表（八达通 / 羊城通 / Suica …），与信用卡选银行一致
        ('交通卡', 'svg:bus'),
        ('饭卡', 'svg:meal'),
        ('话费', 'svg:phone'),
        ('会员卡', 'svg:member'),
        ('加油卡', 'svg:fuel'),
        ('押金', 'svg:deposit'),
        ('Apple ID', 'svg:apple'),
        ('天猫超市卡', '${_app}app_taobao.webp'),
        ('京东超市卡', '${_app}app_jd.webp'),
        ('京东 E 卡', '${_app}app_jd.webp'),
        ('其他充值卡', 'svg:recharge'),
      ]
    ),
    (
      'invest',
      '理财账户',
      [
        // 股票 / 基金点击进入品牌列表（券商 / 基金公司），与信用卡选银行一致
        ('股票', 'svg:stock'),
        ('基金', 'svg:fund'),
        ('黄金', 'svg:gold'),
        ('期货', 'svg:futures'),
        ('保险', 'svg:insurance'),
        ('数字货币', 'svg:crypto'),
        ('定期存款', 'svg:fixed'),
        ('其它理财', 'svg:invest'),
      ]
    ),
    (
      'rc',
      '积分账户',
      [
        ('Reward+', '${_app}app_hsbcrewards.webp'),
      ]
    ),
    (
      'benefit',
      '权益账户',
      [
        // 权益账户由券包生成：点击后进入券包新增/管理，而非普通账户表单
        ('充电权益', 'lbadge:⚡:#F0DBFA'),
        ('加油权益', 'lbadge:⛽:#FFEAD0'),
        ('其他权益', 'lbadge:🎟️:#FFE9BA'),
      ]
    ),
    (
      'receivable',
      '应收账户',
      [
        ('借出', 'svg:lend'),
        ('其他应收', 'svg:receivable'),
      ]
    ),
    (
      'payable',
      '应付账户',
      [
        ('借入', 'svg:borrow'),
        ('其他应付', 'svg:payable'),
      ]
    ),
  ];

  /// 默认全部展开（与原版一致），点分组标题可折叠
  final Set<String> _collapsed = {};

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: pal.surface, shape: BoxShape.circle),
                    child: Icon(Icons.chevron_left, size: 22, color: pal.label),
                  ),
                ),
                Expanded(
                  child: Text(tr('选择类型'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: pal.label)),
                ),
                const SizedBox(width: 36),
              ],
            ),
          ),
          Expanded(
            // 按分组懒构建：首帧只渲染可见的 1-2 组，不再一次性铺开近 100 行
            // （含几十张品牌图标），消除首次打开类型页的卡顿。
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
              itemCount: groups.length,
              itemBuilder: (context, i) => _group(groups[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(
      (String type, String title, List<(String name, String icon)>) g) {
    final open = !_collapsed.contains(g.$1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() {
            if (open) {
              _collapsed.add(g.$1);
            } else {
              _collapsed.remove(g.$1);
            }
          }),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 16, 4, 10),
            child: Row(
              children: [
                Text(g.$2,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: pal.label)),
                const Spacer(),
                Icon(
                    open
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right,
                    size: 20,
                    color: pal.tertiary),
              ],
            ),
          ),
        ),
        if (open)
          Container(
            decoration: BoxDecoration(
                color: pal.surface, borderRadius: BorderRadius.circular(14)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < g.$3.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 56),
                      child: Container(height: 0.5, color: pal.separator),
                    ),
                  _row(g.$1, g.$3[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// 对齐 Web：储蓄卡 / 信用卡先选发卡银行；交通卡 / 股票 / 基金先选品牌；
  /// 其他类型直接进入表单。
  Future<void> _onPickType(String type, (String name, String icon) item) async {
    final isBankCard = (type == 'fund' && item.$1 == '储蓄卡') ||
        (type == 'credit' && item.$1 == '信用卡');
    if (isBankCard) {
      final picked = await Navigator.of(context).push<Map<String, String>>(
        MaterialPageRoute(
          builder: (_) => BankPickerPage(
            controller: widget.controller,
            isCredit: type == 'credit',
          ),
        ),
      );
      if (picked == null) return; // 用户从银行页返回，放弃本次选择
      if (!mounted) return;
      Navigator.pop(context, picked);
      return;
    }

    // 交通卡 / 股票 / 基金：进入品牌列表，选完带 {type,name,icon,region} 回表单
    BrandKind? brandKind;
    if (type == 'recharge' && item.$1 == '交通卡') {
      brandKind = BrandKind.transit;
    } else if (type == 'invest' && item.$1 == '股票') {
      brandKind = BrandKind.stock;
    } else if (type == 'invest' && item.$1 == '基金') {
      brandKind = BrandKind.fund;
    }
    if (brandKind != null) {
      final picked = await Navigator.of(context).push<Map<String, String>>(
        MaterialPageRoute(
          builder: (_) => BrandPickerPage(
            controller: widget.controller,
            kind: brandKind!,
          ),
        ),
      );
      if (picked == null) return; // 用户从品牌页返回，放弃本次选择
      if (!mounted) return;
      Navigator.pop(context, picked);
      return;
    }

    Navigator.pop(context, {'type': type, 'name': item.$1, 'icon': item.$2});
  }

  Widget _row(String type, (String name, String icon) item) {
    return InkWell(
      onTap: () => _onPickType(type, item),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 7, 12, 7),
        child: Row(
          children: [
            // 与资产页账户图标统一：按账户类型分色（对齐 Web .acc-svg.type-*）
            accountTypeIcon(type, item.$2,
                size: 31, circle: true, glyphSize: 16),
            const SizedBox(width: 13),
            Expanded(
              child: Text(item.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: pal.label)),
            ),
            Icon(Icons.chevron_right, size: 18, color: pal.tertiary),
          ],
        ),
      ),
    );
  }
}

/// 积分来源账户多选弹层：列出信用卡，勾选哪些卡的消费计入该 Reward+ 积分账户。
/// 返回选中的账户 id 列表；取消返回 null（保持原配置不变）。
class _RcSourcePickerSheet extends StatefulWidget {
  final List<Account> cards;
  final List<String> selected;
  const _RcSourcePickerSheet({
    required this.cards,
    required this.selected,
  });

  @override
  State<_RcSourcePickerSheet> createState() => _RcSourcePickerSheetState();
}

class _RcSourcePickerSheetState extends State<_RcSourcePickerSheet> {
  late Set<String> picked;
  final search = TextEditingController();
  String query = '';

  @override
  void initState() {
    super.initState();
    picked = widget.selected.toSet();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.cards
        : widget.cards
            .where((a) =>
                a.displayName.toLowerCase().contains(q) ||
                a.cardNo.toLowerCase().contains(q))
            .toList();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            pickerHeader(title: '选择计入积分的信用卡', trailing: '已选 ${picked.length}'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Text(
                tr('勾选后，这些信用卡的消费会计入本 Reward+ 积分账户；'
                    '控制哪些卡累计积分；不勾选则按卡名自动识别汇丰信用卡。'),
                style:
                    TextStyle(fontSize: 11, height: 1.4, color: pal.tertiary),
              ),
            ),
            if (widget.cards.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                      color: pal.surfaceAlt,
                      borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 18, color: pal.tertiary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: search,
                          onChanged: (v) => setState(() => query = v),
                          decoration: InputDecoration(
                            hintText: '搜索信用卡名称',
                            hintStyle:
                                TextStyle(fontSize: 13, color: pal.tertiary),
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          style: TextStyle(fontSize: 13, color: pal.label),
                        ),
                      ),
                      if (query.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            search.clear();
                            setState(() => query = '');
                          },
                          child:
                              Icon(Icons.close, size: 16, color: pal.tertiary),
                        ),
                    ],
                  ),
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                children: [
                  if (q.isNotEmpty && filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 20),
                      child: Center(
                        child: Text(tr('没有找到匹配的信用卡'),
                            style: TextStyle(
                                fontSize: 12.5, color: pal.secondary)),
                      ),
                    ),
                  if (widget.cards.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 18, 10, 20),
                      child: Center(
                        child: Text(tr('暂无信用卡账户'),
                            style: TextStyle(
                                fontSize: 12.5, color: pal.secondary)),
                      ),
                    ),
                  for (final a in filtered)
                    InkWell(
                      onTap: () => setState(() {
                        if (picked.contains(a.id)) {
                          picked.remove(a.id);
                        } else {
                          picked.add(a.id);
                        }
                      }),
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                        child: Row(
                          children: [
                            accountTypeIcon(a.type, a.icon, size: 38),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AccountNameText(
                                  account: a,
                                  style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: pal.label)),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              picked.contains(a.id)
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              size: 19,
                              color: picked.contains(a.id)
                                  ? pal.tint
                                  : pal.separator,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(tr('取消'),
                          style: TextStyle(color: pal.secondary)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(
                          context,
                          widget.cards
                              .where((a) => picked.contains(a.id))
                              .map((a) => a.id)
                              .toList()),
                      style: ElevatedButton.styleFrom(
                          backgroundColor: pal.tint,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                      child: Text(tr('确定')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
