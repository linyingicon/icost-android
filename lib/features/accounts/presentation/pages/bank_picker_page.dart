import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 发卡银行：中国大陆 + 中国香港银行列表，按拼音首字母分组。
/// 对齐 Web openBankPicker：搜索 + 字母索引 + 「其他银行」手动添加。
class BankPreset {
  final String py;
  final String name;
  final String short;
  final String color;
  final bool hasCredit;

  /// 发卡地区：cn 内地 / hk 香港。决定默认币种与多币种开关（对齐 Web regionOf）
  final String region;

  const BankPreset(this.py, this.name, this.short, this.color, this.hasCredit,
      [this.region = 'cn']);

  bool get isHk => region == 'hk';
  String get regionLabel => isHk ? '香港' : '内地';

  /// 信用卡列表里有专用卡面时用 -credit 变体，否则回退普通图标
  String icon(bool isCredit) {
    final variant =
        isCredit && hasCredit ? 'bank_$py-credit.webp' : 'bank_$py.webp';
    return 'assets/icons/$variant';
  }
}

const kBanks = <BankPreset>[
  const BankPreset('beijing', '北京银行', '北京', '#C8102E', true),
  const BankPreset('beijingnongshang', '北京农商银行', '京农', '#00843D', false),
  const BankPreset('guangxibeibuwan', '广西北部湾银行', '北部湾', '#0072BC', false),
  const BankPreset('bohai', '渤海银行', '渤海', '#005BAC', false),
  const BankPreset('changsha', '长沙银行', '长沙', '#0072BC', false),
  const BankPreset('chengdu', '成都银行', '成都', '#005BAC', false),
  const BankPreset('chongqing', '重庆银行', '重庆', '#C8102E', false),
  const BankPreset('chongqingsanxia', '重庆三峡银行', '三峡', '#0072BC', false),
  const BankPreset('dalian', '大连银行', '大连', '#005BAC', false),
  const BankPreset('dongguannongshang', '东莞农商银行', '莞农', '#00843D', false),
  const BankPreset('fudian', '富滇银行', '富滇', '#C8102E', false),
  const BankPreset('gongshang', '工商银行', '工行', '#C7000B', true),
  const BankPreset('guangda', '光大银行', '光大', '#7B2D8E', true),
  const BankPreset('guangfa', '广发银行', '广发', '#D2222E', true),
  const BankPreset('guangzhounongshang', '广州农商银行', '穗农', '#00843D', false),
  const BankPreset('guiyang', '贵阳银行', '贵阳', '#C8102E', false),
  const BankPreset('haerbin', '哈尔滨银行', '哈行', '#005BAC', false),
  const BankPreset('hangzhou', '杭州银行', '杭州', '#005BAC', false),
  const BankPreset('hengfeng', '恒丰银行', '恒丰', '#0072BC', false),
  const BankPreset('huaxia', '华夏银行', '华夏', '#C8102E', true),
  const BankPreset('huishang', '徽商银行', '徽商', '#C8102E', false),
  const BankPreset('jiangsu', '江苏银行', '江苏', '#004EA2', false),
  const BankPreset('jiangxi', '江西银行', '江西', '#C8102E', false),
  const BankPreset('jianshe', '建设银行', '建行', '#0A4EA2', true),
  const BankPreset('jiaotong', '交通银行', '交行', '#005BAC', true),
  const BankPreset('jinzhou', '锦州银行', '锦州', '#C8102E', false),
  const BankPreset('jiujiang', '九江银行', '九江', '#0072BC', false),
  const BankPreset('lanzhou', '兰州银行', '兰州', '#C8102E', false),
  const BankPreset('minsheng', '民生银行', '民生', '#0A54A0', true),
  const BankPreset('nanjing', '南京银行', '南京', '#C8102E', false),
  const BankPreset('neimenggu', '内蒙古银行', '内蒙', '#0072BC', false),
  const BankPreset('ningbo', '宁波银行', '宁波', '#0072BC', false),
  const BankPreset('nongye', '农业银行', '农行', '#00843D', false),
  const BankPreset('pingan', '平安银行', '平安', '#F08200', false),
  const BankPreset('pufa', '浦发银行', '浦发', '#0B4EA2', true),
  const BankPreset('qilu', '齐鲁银行', '齐鲁', '#005BAC', false),
  const BankPreset('qingdao', '青岛银行', '青岛', '#0072BC', false),
  const BankPreset('shanghai', '上海银行', '上海', '#0066B3', false),
  const BankPreset('shanghainongshang', '上海农商银行', '沪农', '#00843D', false),
  const BankPreset('shenzhennongshang', '深圳农商银行', '深农', '#00843D', false),
  const BankPreset('shengjing', '盛京银行', '盛京', '#C8102E', false),
  const BankPreset('suzhou', '苏州银行', '苏州', '#005BAC', false),
  const BankPreset('taizhou', '台州银行', '台州', '#0072BC', false),
  const BankPreset('tianjin', '天津银行', '天津', '#005BAC', false),
  const BankPreset('wenzhou', '温州银行', '温州', '#C8102E', false),
  const BankPreset('xiamen', '厦门银行', '厦门', '#005BAC', false),
  const BankPreset('xian', '西安银行', '西安', '#005BAC', false),
  const BankPreset('xingye', '兴业银行', '兴业', '#0057A7', true),
  const BankPreset('youzheng', '邮储银行', '邮储', '#007A33', true),
  const BankPreset('zhaoshang', '招商银行', '招行', '#D6001C', true),
  const BankPreset('zhengzhou', '郑州银行', '郑州', '#005BAC', false),
  const BankPreset('zheshang', '浙商银行', '浙商', '#E60012', false),
  const BankPreset('zhongguo', '中国银行', '中行', '#B10018', false),
  const BankPreset('zhongxin', '中信银行', '中信', '#D7000F', true),
  const BankPreset('zhongyuan', '中原银行', '中原', '#C8102E', false),
  const BankPreset('dongya', '东亚银行', '东亚', '#E60012', false, 'hk'),
  const BankPreset('daxin', '大新银行', '大新', '#00843D', false, 'hk'),
  const BankPreset('gongyinyazhou', '工银亚洲', '工银', '#C7000B', false, 'hk'),
  const BankPreset('huifeng', '汇丰银行(香港)', '汇丰', '#DB0011', false, 'hk'),
  const BankPreset('hengsheng', '恒生银行', '恒生', '#007A33', false, 'hk'),
  const BankPreset('huaqi', '花旗银行(香港)', '花旗', '#003B70', false, 'hk'),
  const BankPreset('jianxingyazhou', '建行亚洲', '建亚', '#0A4EA2', false, 'hk'),
  const BankPreset('livi', 'livi bank', 'livi', '#0A2540', false, 'hk'),
  const BankPreset('mox', 'Mox Bank', 'Mox', '#0033A0', false, 'hk'),
  const BankPreset('nanyang', '南洋商业银行', '南洋', '#C8102E', false, 'hk'),
  const BankPreset('shanghaishangye', '上海商业银行', '上商', '#005BAC', false, 'hk'),
  const BankPreset('mayi', '蚂蚁银行(香港)', '蚂蚁', '#1677FF', false, 'hk'),
  const BankPreset('fusion', '富融银行', '富融', '#0047AB', false, 'hk'),
  const BankPreset('pinganshuzi', '平安数字银行', '平安', '#F08200', false, 'hk'),
  const BankPreset('welab', 'WeLab Bank', 'W', '#FF4D6D', false, 'hk'),
  const BankPreset('xingzhan', '星展银行(香港)', '星展', '#EC1C24', false, 'hk'),
  const BankPreset('zhada', '渣打银行(香港)', '渣打', '#0473B1', false, 'hk'),
  const BankPreset('zhaoshangyonglong', '招商永隆银行', '永隆', '#D6001C', false, 'hk'),
  const BankPreset('zhongan', '众安银行', 'ZA', '#2E5BFF', false, 'hk'),
  const BankPreset('zhongxinguoji', '中信银行(国际)', '信银', '#D7000F', false, 'hk'),
  const BankPreset('zhongyinhk', '中国银行(香港)', '中银', '#B10018', false, 'hk'),
  // ---- 内地补充：城商行 / 农商行 / 互联网银行 / 外资银行（中国） ----
  // 没有专用卡面的银行会在列表里显示品牌色圆形 + 简称首字，不影响使用。
  const BankPreset('huaxing', '广东华兴银行', '华兴', '#005BAC', false),
  const BankPreset('nanyue', '广东南粤银行', '南粤', '#005BAC', false),
  const BankPreset('guangzhou', '广州银行', '广州', '#C8102E', false),
  const BankPreset('zhuhai', '珠海华润银行', '珠海', '#C8102E', false),
  const BankPreset('dongguan', '东莞银行', '东莞', '#005BAC', false),
  const BankPreset('shundenongshang', '顺德农商银行', '顺德农商', '#00843D', false),
  const BankPreset('hebei', '河北银行', '河北', '#C8102E', false),
  const BankPreset('zhangjiakou', '张家口银行', '张家口', '#C8102E', false),
  const BankPreset('hubei', '湖北银行', '湖北', '#C8102E', false),
  const BankPreset('hankou', '汉口银行', '汉口', '#005BAC', false),
  const BankPreset('wuhannongshang', '武汉农商银行', '武汉农商', '#00843D', false),
  const BankPreset('hunan', '湖南银行', '湖南', '#C8102E', false),
  const BankPreset('jilin', '吉林银行', '吉林', '#C8102E', false),
  const BankPreset('longjiang', '龙江银行', '龙江', '#005BAC', false),
  const BankPreset('luoyang', '洛阳银行', '洛阳', '#C8102E', false),
  const BankPreset('jinshang', '晋商银行', '晋商', '#C8102E', false),
  const BankPreset('changan', '长安银行', '长安', '#005BAC', false),
  const BankPreset('gansu', '甘肃银行', '甘肃', '#C8102E', false),
  const BankPreset('kunlun', '昆仑银行', '昆仑', '#C8102E', false),
  const BankPreset('wulumuqi', '乌鲁木齐银行', '乌鲁木齐', '#0072BC', false),
  const BankPreset('xinjiang', '新疆银行', '新疆', '#C8102E', false),
  const BankPreset('ningxia', '宁夏银行', '宁夏', '#C8102E', false),
  const BankPreset('qinghai', '青海银行', '青海', '#0072BC', false),
  const BankPreset('xizang', '西藏银行', '西藏', '#0072BC', false),
  const BankPreset('mengshang', '蒙商银行', '蒙商', '#00843D', false),
  const BankPreset('sichuan', '四川银行', '四川', '#C8102E', false),
  const BankPreset('tianfu', '天府银行', '天府', '#C8102E', false),
  const BankPreset('changchenghuaxi', '长城华西银行', '长城', '#C8102E', false),
  const BankPreset('guizhou', '贵州银行', '贵州', '#C8102E', false),
  const BankPreset('guilin', '桂林银行', '桂林', '#00843D', false),
  const BankPreset('hainan', '海南银行', '海南', '#0072BC', false),
  const BankPreset('weihai', '威海银行', '威海', '#0072BC', false),
  const BankPreset('weifang', '潍坊银行', '潍坊', '#0072BC', false),
  const BankPreset('yantai', '烟台银行', '烟台', '#0072BC', false),
  const BankPreset('shaoxing', '绍兴银行', '绍兴', '#0072BC', false),
  const BankPreset('jiaxing', '嘉兴银行', '嘉兴', '#0072BC', false),
  const BankPreset('huzhou', '湖州银行', '湖州', '#0072BC', false),
  const BankPreset('jinhua', '金华银行', '金华', '#0072BC', false),
  const BankPreset('chouzhou', '稠州银行', '稠州', '#0072BC', false),
  const BankPreset('tailong', '泰隆银行', '泰隆', '#0072BC', false),
  const BankPreset('mintai', '民泰银行', '民泰', '#0072BC', false),
  const BankPreset('wuxi', '无锡银行', '无锡', '#005BAC', false),
  const BankPreset('jiangyin', '江阴银行', '江阴', '#00843D', false),
  const BankPreset('jiangnan', '江南农商银行', '江南农商', '#00843D', false),
  const BankPreset('zijin', '紫金农商银行', '紫金农商', '#00843D', false),
  const BankPreset('changshu', '常熟农商银行', '常熟农商', '#00843D', false),
  const BankPreset('zhangjiagang', '张家港农商银行', '张家港农商', '#00843D', false),
  const BankPreset('kunshan', '昆山农商银行', '昆山农商', '#00843D', false),
  const BankPreset('tianjinnongshang', '天津农商银行', '天津农商', '#00843D', false),
  const BankPreset('qingdaonongshang', '青岛农商银行', '青岛农商', '#00843D', false),
  const BankPreset('chongqingnongshang', '重庆农商银行', '重庆农商', '#00843D', false),
  const BankPreset('chengdunongshang', '成都农商银行', '成都农商', '#00843D', false),
  const BankPreset('nongxin', '农村信用社', '农信', '#00843D', false),
  const BankPreset('nongshang', '农村商业银行', '农商', '#00843D', false),
  const BankPreset('weizhong', '微众银行', '微众', '#1677FF', false),
  const BankPreset('wangshang', '网商银行', '网商', '#FF6A00', false),
  const BankPreset('xinwang', '新网银行', '新网', '#0072BC', false),
  const BankPreset('baixin', '百信银行', '百信', '#0057A7', false),
  const BankPreset('suning', '苏宁银行', '苏宁', '#FF6600', false),
  const BankPreset('zhongbang', '众邦银行', '众邦', '#C8102E', false),
  const BankPreset('jincheng', '金城银行', '金城', '#005BAC', false),
  const BankPreset('yilian', '亿联银行', '亿联', '#005BAC', false),
  const BankPreset('lanhai', '蓝海银行', '蓝海', '#0072BC', false),
  const BankPreset('sanxiang', '三湘银行', '三湘', '#005BAC', false),
  const BankPreset('fumin', '富民银行', '富民', '#00843D', false),
  const BankPreset('xinan', '新安银行', '新安', '#005BAC', false),
  const BankPreset('huatong', '华通银行', '华通', '#005BAC', false),
  const BankPreset('keshang', '客商银行', '客商', '#C8102E', false),
  const BankPreset('zhenxing', '振兴银行', '振兴', '#C8102E', false),
  const BankPreset('yumin', '裕民银行', '裕民', '#00843D', false),
  const BankPreset('huifengcn', '汇丰银行(中国)', '汇丰', '#DB0011', false),
  const BankPreset('huaqicn', '花旗银行(中国)', '花旗', '#003B70', false),
  const BankPreset('zhadacn', '渣打银行(中国)', '渣打', '#0473B1', false),
  const BankPreset('xingzhancn', '星展银行(中国)', '星展', '#EC1C24', false),
  const BankPreset('dongyacn', '东亚银行(中国)', '东亚', '#E60012', false),
];

/// 全部银行图标（含信用卡 -credit 变体），供 App 启动空闲预热。
/// 银行页一次铺开上百家银行 logo，首次打开若现场解码会明显卡顿。
final kBankPresetIcons = <String>{
  for (final b in kBanks) ...[b.icon(false), b.icon(true)],
}.toList();

/// 储蓄卡 / 信用卡点选后先进入本页，选银行后才进账户表单。
class BankPickerPage extends StatefulWidget {
  final AppController controller;
  final bool isCredit;

  const BankPickerPage(
      {super.key, required this.controller, required this.isCredit});

  @override
  State<BankPickerPage> createState() => _BankPickerPageState();
}

class _BankPickerPageState extends State<BankPickerPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _query = '';
  final Map<String, GlobalKey> _letterKeys = {};

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// 分组：按拼音首字母，按字母排序
  List<(String letter, List<BankPreset> banks)> _groups() {
    final map = <String, List<BankPreset>>{};
    for (final b in kBanks) {
      final letter = b.py.isEmpty ? '#' : b.py[0].toUpperCase();
      (map[letter] ??= <BankPreset>[]).add(b);
    }
    final letters = map.keys.toList()..sort();
    // 组内按拼音排序：新增银行直接追加在列表末尾也能保持字母顺序
    for (final l in letters) {
      map[l]!.sort((a, b) => a.py.compareTo(b.py));
    }
    return [for (final l in letters) (l, map[l]!)];
  }

  List<(String letter, List<BankPreset> banks)> _filtered() {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _groups();
    return [
      for (final g in _groups())
        (
          g.$1,
          g.$2
              .where((b) =>
                  b.name.toLowerCase().contains(q) ||
                  b.short.toLowerCase().contains(q) ||
                  b.py.toLowerCase().contains(q))
              .toList(),
        )
    ].where((g) => g.$2.isNotEmpty).toList();
  }

  void _pick(BankPreset b) {
    Navigator.pop(context, <String, String>{
      'type': widget.isCredit ? 'credit' : 'fund',
      'name': '${b.name}${widget.isCredit ? '信用卡' : '储蓄卡'}',
      'label': b.name,
      'icon': b.icon(widget.isCredit),
      'region': b.region,
    });
  }

  /// 其他银行：不手选地区，保存时由后台按最终账户名判断（内地 CNY 单币种 /
  /// 香港 CNY 余额 + 多币种）
  void _pickOther() {
    Navigator.pop(context, <String, String>{
      'type': widget.isCredit ? 'credit' : 'fund',
      'name': widget.isCredit ? '信用卡' : '储蓄卡',
      'icon': widget.isCredit ? 'svg:creditCard' : 'svg:card',
    });
  }

  void _scrollTo(String letter) {
    final ctx = _letterKeys[letter]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx,
        alignment: 0.0, duration: const Duration(milliseconds: 200));
  }

  @override
  Widget build(BuildContext context) {
    final isCredit = widget.isCredit;
    final groups = _filtered();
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
                        Text(isCredit ? '选择信用卡' : '选择储蓄卡',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: pal.label)),
                        const SizedBox(height: 2),
                        Text(tr('选发卡银行 · 可搜索或按字母跳转'),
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
            // 搜索框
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
                          hintText: '搜索银行，如 招商、工商、汇丰',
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
              child: Stack(
                children: [
                  ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      // 其他银行：手动添加
                      _otherBankTile(isCredit),
                      const SizedBox(height: 6),
                      if (groups.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: Text(tr('没有找到这家银行，可用上面的「其他银行」手动添加'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12.5, color: pal.secondary)),
                          ),
                        ),
                      for (final g in groups) _group(g.$1, g.$2, isCredit),
                    ],
                  ),
                  // 右侧字母索引（仅无搜索时显示）
                  if (_query.isEmpty && groups.isNotEmpty)
                    Positioned(
                      right: 2,
                      top: 8,
                      bottom: 8,
                      child: SizedBox(
                        width: 22,
                        child: ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: groups.length,
                          itemBuilder: (ctx, i) => GestureDetector(
                            onTap: () => _scrollTo(groups[i].$1),
                            behavior: HitTestBehavior.opaque,
                            child: SizedBox(
                              height: 18,
                              child: Center(
                                child: Text(groups[i].$1,
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        color: pal.tint)),
                              ),
                            ),
                          ),
                        ),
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

  Widget _otherBankTile(bool isCredit) => Material(
        color: pal.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: optionRow(
          icon: Icons.account_balance,
          iconSize: 32,
          title: '其他银行',
          sub: '列表里没有？手动添加',
          onTap: _pickOther,
        ),
      );

  Widget _group(String letter, List<BankPreset> banks, bool isCredit) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: _letterKeys.putIfAbsent(letter, () => GlobalKey()),
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
            child: Text(letter,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: pal.secondary)),
          ),
          Material(
            color: pal.surface,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < banks.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 56),
                      child: Container(height: 0.5, color: pal.separator),
                    ),
                  _bankRow(banks[i], isCredit),
                ],
              ],
            ),
          ),
        ],
      );

  Widget _bankRow(BankPreset b, bool isCredit) => optionRow(
        iconSize: 32,
        iconChild: ClipOval(
          child: Image.asset(b.icon(isCredit),
              width: 32,
              height: 32,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: hexColor(b.color), shape: BoxShape.circle),
                    child: Text(b.short.substring(0, 1),
                        style: const TextStyle(
                            fontSize: 13,
                            color: Colors.white,
                            fontWeight: FontWeight.w600)),
                  )),
        ),
        title: b.name,
        sub: b.isHk ? '香港' : '内地',
        onTap: () => _pick(b),
      );
}
