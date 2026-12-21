import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 品牌预设：交通卡 / 券商（股票账户）/ 基金公司通用结构。
/// 每个品牌都配置了对应 App 的真实图标（assets/icons/brand_*.webp），
/// 与银行选择器一致，不使用自绘占位图。
class BrandPreset {
  final String name; // 完整名称，落库为账户名
  final String short; // 简称（列表兜底首字、搜索）
  final String py; // 拼音/英文索引，用于搜索与分组
  final String color; // 品牌色（兜底圆形底色）
  final String? icon; // 专用图标资源（可选）
  final String region; // 发卡/发行地区：cn / hk / jp / kr …

  const BrandPreset(
    this.name,
    this.short,
    this.py,
    this.color, {
    this.icon,
    this.region = 'cn',
  });
}

/// 交通卡：香港 / 澳门 / 内地 / 日本 / 韩国交通卡，全部集中在品牌列表内。
/// 外层「交通卡」入口只保留一个总入口，不再单列具体卡；八达通也收进这里。
/// 全部使用对应 App 的真实图标（brand_*.webp / app_*.webp）。
const kTransitCards = <BrandPreset>[
  BrandPreset('八达通', '八达通', 'badatong', '#00A651',
      icon: 'assets/icons/app_octopus.webp', region: 'hk'),
  BrandPreset('澳门通', '澳门通', 'aomentong', '#E4002B',
      icon: 'assets/icons/brand_aomentong.webp', region: 'hk'),
  BrandPreset('羊城通', '羊城通', 'yangchengtong', '#E60012',
      icon: 'assets/icons/brand_yangchengtong.webp'),
  BrandPreset('深圳通', '深圳通', 'shenzhentong', '#005BAC',
      icon: 'assets/icons/brand_shenzhentong.webp'),
  BrandPreset('北京一卡通', '一卡通', 'beijingyikatong', '#C8102E',
      icon: 'assets/icons/brand_beijingyikatong.webp'),
  BrandPreset('上海交通卡', '交通卡', 'shanghaitong', '#0072BC',
      icon: 'assets/icons/brand_shanghaitong.webp'),
  BrandPreset('岭南通', '岭南通', 'lingnantong', '#E60012',
      icon: 'assets/icons/brand_lingnantong.webp'),
  BrandPreset('武汉通', '武汉通', 'wuhantong', '#00843D',
      icon: 'assets/icons/brand_wuhantong.webp'),
  BrandPreset('天府通', '天府通', 'tianfutong', '#C8102E',
      icon: 'assets/icons/brand_tianfutong.webp'),
  BrandPreset('杭州通', '杭州通', 'hangzhoutong', '#0072BC',
      icon: 'assets/icons/brand_hangzhoutong.webp'),
  BrandPreset('南京市民卡', '市民卡', 'nanjingshiminka', '#005BAC',
      icon: 'assets/icons/brand_nanjingshiminka.webp'),
  BrandPreset('苏州通', '苏州通', 'suzhoutong', '#E60012',
      icon: 'assets/icons/brand_suzhoutong.webp'),
  BrandPreset('Suica', 'Suica', 'suica', '#78BE20',
      icon: 'assets/icons/app_suica.webp', region: 'jp'),
  BrandPreset('ICOCA', 'ICOCA', 'icoca', '#00A0B0',
      icon: 'assets/icons/app_icoca.webp', region: 'jp'),
  BrandPreset('PASMO', 'PASMO', 'pasmo', '#00A7DB',
      icon: 'assets/icons/app_pasmo.webp', region: 'jp'),
  BrandPreset('Tmoney', 'Tmoney', 'tmoney', '#0080C9',
      icon: 'assets/icons/app_tmoney.webp', region: 'kr'),
  BrandPreset('WOWPASS', 'WOWPASS', 'wowpass', '#FF5A1F',
      icon: 'assets/icons/app_wowpass.webp', region: 'kr'),
];

/// 股票账户（券商）：内地主流券商 + 香港主流券商 + 港美股交易 App。
/// 全部使用对应 App 的真实图标（brand_*.webp）。
const kStockBrokers = <BrandPreset>[
  // —— 内地券商 ——
  BrandPreset('华泰证券', '华泰', 'huatai', '#C8102E',
      icon: 'assets/icons/brand_huatai.webp'),
  BrandPreset('中信证券', '中信', 'zhongxin', '#D7000F',
      icon: 'assets/icons/brand_zhongxin.webp'),
  BrandPreset('国泰君安', '国泰', 'guotai', '#005BAC',
      icon: 'assets/icons/brand_guotai.webp'),
  BrandPreset('招商证券', '招证', 'zhaoshang', '#D6001C',
      icon: 'assets/icons/brand_zhaoshang.webp'),
  BrandPreset('广发证券', '广发', 'guangfa', '#D2222E',
      icon: 'assets/icons/brand_guangfa.webp'),
  BrandPreset('中金公司', '中金', 'zhongjin', '#B10018',
      icon: 'assets/icons/brand_zhongjin.webp'),
  BrandPreset('申万宏源', '申万', 'shenwan', '#C8102E',
      icon: 'assets/icons/brand_shenwan.webp'),
  BrandPreset('中信建投', '建投', 'zhongxinjiantou', '#005BAC',
      icon: 'assets/icons/brand_zhongxinjiantou.webp'),
  BrandPreset('银河证券', '银河', 'yinhe', '#0072BC',
      icon: 'assets/icons/brand_yinhe.webp'),
  BrandPreset('国信证券', '国信', 'guoxin', '#E60012',
      icon: 'assets/icons/brand_guoxin.webp'),
  BrandPreset('东方财富', '东财', 'dongfangcaifu', '#FF6600',
      icon: 'assets/icons/brand_dongfangcaifu.webp'),
  BrandPreset('同花顺', '同花顺', 'tonghuashun', '#F08200',
      icon: 'assets/icons/brand_tonghuashun.webp'),
  BrandPreset('雪球', '雪球', 'xueqiu', '#FF6600',
      icon: 'assets/icons/brand_xueqiu.webp'),
  BrandPreset('大智慧', '大智慧', 'dazhihui', '#C8102E',
      icon: 'assets/icons/brand_dazhihui.webp'),
  // —— 香港券商 / 港美股交易平台 ——
  BrandPreset('富途牛牛', '富途', 'futu', '#FF6200',
      icon: 'assets/icons/brand_futu.webp', region: 'hk'),
  BrandPreset('老虎证券', '老虎', 'laohu', '#FF6A00',
      icon: 'assets/icons/brand_laohu.webp', region: 'hk'),
  BrandPreset('长桥证券', '长桥', 'changqiao', '#1677FF',
      icon: 'assets/icons/brand_changqiao.webp', region: 'hk'),
  BrandPreset('盈透证券', '盈透', 'yingtou', '#C8102E',
      icon: 'assets/icons/brand_yingtou.webp', region: 'hk'),
  BrandPreset('汇丰证券', '汇丰', 'huifeng', '#DB0011',
      icon: 'assets/icons/brand_huifeng.webp', region: 'hk'),
  BrandPreset('辉立证券', '辉立', 'huili', '#0072BC',
      icon: 'assets/icons/brand_huili.webp', region: 'hk'),
  BrandPreset('耀才证券', '耀才', 'yaocai', '#FF6600',
      icon: 'assets/icons/brand_yaocai.webp', region: 'hk'),
  BrandPreset('时富证券', '时富', 'shifu', '#0072BC',
      icon: 'assets/icons/brand_shifu.webp', region: 'hk'),
  BrandPreset('致富证券', '致富', 'zhifu', '#E60012',
      icon: 'assets/icons/brand_zhifu.webp', region: 'hk'),
  BrandPreset('艾德证券', '艾德', 'aide', '#005BAC',
      icon: 'assets/icons/brand_aide.webp', region: 'hk'),
  BrandPreset('大华继显', '大华', 'dahua', '#005BAC',
      icon: 'assets/icons/brand_dahua.webp', region: 'hk'),
  BrandPreset('大和证券', '大和', 'dahe', '#C8102E',
      icon: 'assets/icons/brand_dahe.webp', region: 'hk'),
  BrandPreset('野村证券', '野村', 'yecun', '#005BAC',
      icon: 'assets/icons/brand_yecun.webp', region: 'hk'),
  BrandPreset('中信证券(香港)', '中信香港', 'zhongxin-hk', '#D7000F',
      icon: 'assets/icons/brand_zhongxin-hk.webp', region: 'hk'),
  BrandPreset('国泰君安国际', '国泰国际', 'guotai-intl', '#005BAC',
      icon: 'assets/icons/brand_guotai-intl.webp', region: 'hk'),
  BrandPreset('海通国际', '海通', 'haitong-intl', '#0072BC',
      icon: 'assets/icons/brand_haitong-intl.webp', region: 'hk'),
  BrandPreset('中银国际', '中银国际', 'zhongyin-intl', '#C8102E',
      icon: 'assets/icons/brand_zhongyin-intl.webp', region: 'hk'),
  BrandPreset('交银国际', '交银', 'jiaoyin-intl', '#005BAC',
      icon: 'assets/icons/brand_jiaoyin-intl.webp', region: 'hk'),
  BrandPreset('招银国际', '招银', 'zhaoyin-intl', '#D6001C',
      icon: 'assets/icons/brand_zhaoyin-intl.webp', region: 'hk'),
  BrandPreset('银河国际', '银河国际', 'yinhe-intl', '#0072BC',
      icon: 'assets/icons/brand_yinhe-intl.webp', region: 'hk'),
  BrandPreset('华泰国际', '华泰国际', 'huatai-intl', '#C8102E',
      icon: 'assets/icons/brand_huatai-intl.webp', region: 'hk'),
  BrandPreset('广发香港', '广发香港', 'guangfa-hk', '#D2222E',
      icon: 'assets/icons/brand_guangfa-hk.webp', region: 'hk'),
  BrandPreset('兴证国际', '兴证', 'xingzheng-intl', '#005BAC',
      icon: 'assets/icons/brand_xingzheng-intl.webp', region: 'hk'),
  BrandPreset('申万宏源香港', '申万香港', 'shenwan-hk', '#C8102E',
      icon: 'assets/icons/brand_shenwan-hk.webp', region: 'hk'),
  BrandPreset('国元国际', '国元', 'guoyuan-intl', '#005BAC',
      icon: 'assets/icons/brand_guoyuan-intl.webp', region: 'hk'),
  BrandPreset('摩根士丹利', '大摩', 'morgan', '#C8102E',
      icon: 'assets/icons/brand_morgan.webp', region: 'hk'),
  BrandPreset('瑞银', '瑞银', 'ubs', '#E60012',
      icon: 'assets/icons/brand_ubs.webp', region: 'hk'),
  BrandPreset('花旗', '花旗', 'citi', '#005BAC',
      icon: 'assets/icons/brand_citi.webp', region: 'hk'),
];

/// 基金账户（基金公司 / 销售平台），全部使用对应 App 的真实图标（brand_*.webp）。
const kFundCompanies = <BrandPreset>[
  BrandPreset('蚂蚁财富', '蚂蚁', 'mayicaifu', '#1677FF',
      icon: 'assets/icons/brand_mayicaifu.webp'),
  BrandPreset('天天基金', '天天', 'tiantian', '#FF6600',
      icon: 'assets/icons/brand_tiantian.webp'),
  BrandPreset('支付宝基金', '支付宝', 'zhifubao', '#1677FF',
      icon: 'assets/icons/brand_zhifubao.webp'),
  BrandPreset('微信理财通', '理财通', 'licaitong', '#07C160',
      icon: 'assets/icons/brand_licaitong.webp'),
  BrandPreset('易方达基金', '易方达', 'yifangda', '#C8102E',
      icon: 'assets/icons/brand_yifangda.webp'),
  BrandPreset('华夏基金', '华夏', 'huaxia', '#005BAC',
      icon: 'assets/icons/brand_huaxia.webp'),
  BrandPreset('嘉实基金', '嘉实', 'jiashi', '#0072BC',
      icon: 'assets/icons/brand_jiashi.webp'),
  BrandPreset('南方基金', '南方', 'nanfang', '#C8102E',
      icon: 'assets/icons/brand_nanfang.webp'),
  BrandPreset('广发基金', '广发', 'guangfa-fund', '#D2222E',
      icon: 'assets/icons/brand_guangfa-fund.webp'),
  BrandPreset('博时基金', '博时', 'boshi', '#005BAC',
      icon: 'assets/icons/brand_boshi.webp'),
  BrandPreset('汇添富基金', '汇添富', 'huitianfu', '#0072BC',
      icon: 'assets/icons/brand_huitianfu.webp'),
  BrandPreset('富国基金', '富国', 'fuguo', '#C8102E',
      icon: 'assets/icons/brand_fuguo.webp'),
  BrandPreset('招商基金', '招商', 'zhaoshang-fund', '#D6001C',
      icon: 'assets/icons/brand_zhaoshang-fund.webp'),
  BrandPreset('鹏华基金', '鹏华', 'penghua', '#005BAC',
      icon: 'assets/icons/brand_penghua.webp'),
  BrandPreset('中欧基金', '中欧', 'zhongou', '#0072BC',
      icon: 'assets/icons/brand_zhongou.webp'),
  BrandPreset('景顺长城', '景顺', 'jingshun', '#C8102E',
      icon: 'assets/icons/brand_jingshun.webp'),
  BrandPreset('工银瑞信', '工银', 'gongyin', '#C7000B',
      icon: 'assets/icons/brand_gongyin.webp'),
  BrandPreset('建信基金', '建信', 'jianxin', '#0A4EA2',
      icon: 'assets/icons/brand_jianxin.webp'),
];

/// 全部品牌图标（交通卡 / 券商 / 基金），供 App 启动空闲预热，
/// 首次打开品牌选择页时不再现场批量解码。
final kBrandPresetIcons = <String>{
  for (final b in [...kTransitCards, ...kStockBrokers, ...kFundCompanies])
    if (b.icon != null) b.icon!,
}.toList();

/// 品牌类别：决定展示标题、落库 type 与默认图标。
enum BrandKind { transit, stock, fund }

extension BrandKindX on BrandKind {
  String get title => switch (this) {
        BrandKind.transit => '交通卡',
        BrandKind.stock => '股票账户',
        BrandKind.fund => '基金账户',
      };
  String get type => switch (this) {
        BrandKind.transit => 'recharge',
        BrandKind.stock => 'invest',
        BrandKind.fund => 'invest',
      };
  String get fallbackIcon => switch (this) {
        BrandKind.transit => 'svg:bus',
        BrandKind.stock => 'svg:stock',
        BrandKind.fund => 'svg:fund',
      };
  String get searchHint => switch (this) {
        BrandKind.transit => '搜索交通卡，如 羊城通、深圳通、Suica',
        BrandKind.stock => '搜索券商，如 华泰、富途、耀才',
        BrandKind.fund => '搜索基金，如 易方达、天天基金、华夏',
      };
  List<BrandPreset> get presets => switch (this) {
        BrandKind.transit => kTransitCards,
        BrandKind.stock => kStockBrokers,
        BrandKind.fund => kFundCompanies,
      };
}

/// 交通卡 / 股票 / 基金 的品牌列表页：点击类型入口后进入，
/// 选具体品牌带 {type, name, icon, region} 回到表单。
/// 交互与 BankPickerPage 一致：搜索 + 品牌图标（专用图或品牌色兜底）+ 手动添加。
class BrandPickerPage extends StatefulWidget {
  final AppController controller;
  final BrandKind kind;

  const BrandPickerPage({
    super.key,
    required this.controller,
    required this.kind,
  });

  @override
  State<BrandPickerPage> createState() => _BrandPickerPageState();
}

class _BrandPickerPageState extends State<BrandPickerPage> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<BrandPreset> _filtered() {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return widget.kind.presets;
    return widget.kind.presets
        .where((b) =>
            b.name.toLowerCase().contains(q) ||
            b.short.toLowerCase().contains(q) ||
            b.py.toLowerCase().contains(q))
        .toList();
  }

  void _pick(BrandPreset b) {
    final picked = <String, String>{
      'type': widget.kind.type,
      'name': b.name,
      'label': b.short,
      'icon': b.icon ?? widget.kind.fallbackIcon,
      'region': b.region,
    };
    // 股票 / 基金品牌保存后仍要进入「添加持仓」流程（和原来选「股票/基金」一致）
    if (widget.kind == BrandKind.stock || widget.kind == BrandKind.fund) {
      picked['_autoAddHoldings'] = '1';
    }
    Navigator.pop(context, picked);
  }

  /// 手动添加：列表里没有时，落库通用图标 + 类型名，名称留空让用户填。
  void _pickOther() {
    Navigator.pop(context, <String, String>{
      'type': widget.kind.type,
      'name': '',
      'icon': widget.kind.fallbackIcon,
    });
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final list = _filtered();
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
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
                      child:
                          Icon(Icons.chevron_left, size: 22, color: pal.label),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('选择${kind.title}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(tr('可搜索，或选「其他」手动添加'),
                            textAlign: TextAlign.center,
                            style:
                                TextStyle(fontSize: 11, color: pal.secondary)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 36),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    Icon(Icons.search, size: 18, color: pal.tertiary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _search,
                        onChanged: (v) => setState(() => _query = v),
                        decoration: InputDecoration(
                          hintText: kind.searchHint,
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
                    if (_query.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                        child: Icon(Icons.close, size: 16, color: pal.tertiary),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  Material(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: optionRow(
                      icon: Icons.add_circle_outline,
                      title: '其他${kind.title}',
                      sub: '列表里没有？手动添加',
                      onTap: _pickOther,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text('没有找到，可用上面的「其他${kind.title}」手动添加',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 12.5, color: pal.secondary)),
                      ),
                    ),
                  Material(
                    color: pal.surface,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < list.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.only(left: 56),
                              child:
                                  Container(height: 0.5, color: pal.separator),
                            ),
                          _brandRow(list[i]),
                        ],
                      ],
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

  Widget _brandRow(BrandPreset b) => optionRow(
        iconSize: 32,
        iconChild: b.icon != null
            ? ClipOval(
                child: Image.asset(
                  b.icon!,
                  width: 32,
                  height: 32,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _fallback(b),
                ),
              )
            : _fallback(b),
        title: b.name,
        sub: _regionLabel(b.region),
        onTap: () => _pick(b),
      );

  /// 仅在图标资源加载失败时兜底：用中性类别图标，不使用自绘品牌色圆形+首字。
  Widget _fallback(BrandPreset b) => Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: pal.surface, shape: BoxShape.circle),
        child: Icon(
          switch (widget.kind) {
            BrandKind.transit => Icons.directions_bus_outlined,
            BrandKind.stock => Icons.show_chart_outlined,
            BrandKind.fund => Icons.savings_outlined,
          },
          size: 18,
          color: pal.secondary,
        ),
      );

  String _regionLabel(String region) => switch (region) {
        'hk' => '香港',
        'jp' => '日本',
        'kr' => '韩国',
        _ => '内地',
      };
}
