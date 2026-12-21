/// 账户图标「对应」映射：把老数据 / 样例里的通用 svg: 线性图标，
/// 按账户名称升级为「添加账户 → 选择类型」里同款的真实品牌图（app_*.webp / bank_*.webp）。
///
/// 这样资产页里「支付宝」显示的就是添加账户时选支付宝的那张 logo，两处一一对应。
/// 匹配不到品牌关键词时原样返回，继续走 icoGlyph 线性图标兜底，不影响自定义账户。
String brandIconFor(String name, String type, String icon) {
  // 已经是真实图片资源（含用户自己选的图标）：保持不动
  final lower = icon.toLowerCase();
  if (lower.endsWith('.webp') ||
      lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.svg')) {
    return icon;
  }

  final n = name.toLowerCase();
  // 顺序敏感：更具体的品牌排在泛词前（如「Reward+」要用积分专属图，不能被「汇丰」抢先）
  const pairs = <(String key, String asset)>[
    ('支付宝', 'assets/icons/app_alipay.webp'),
    ('alipay', 'assets/icons/app_alipay.webp'),
    ('余额宝', 'assets/icons/app_yuebao.webp'),
    ('余利宝', 'assets/icons/app_yulibao.webp'),
    ('蚂蚁财富', 'assets/icons/app_mayicaiwu.webp'),
    ('微信零钱通', 'assets/icons/app_wechat.webp'),
    ('微信', 'assets/icons/app_wechat.webp'),
    ('wechat', 'assets/icons/app_wechat.webp'),
    ('paypal', 'assets/icons/app_paypal.webp'),
    ('云闪付', 'assets/icons/app_yunshanfu.webp'),
    ('京东小金库', 'assets/icons/app_xiaojinku.webp'),
    ('京东金融', 'assets/icons/app_jdjr.webp'),
    // 京东基金 / 京东：理财类账户常直接以「京东基金」命名，用京东品牌图兜底
    ('京东基金', 'assets/icons/app_jd.webp'),
    ('京东', 'assets/icons/app_jd.webp'),
    ('长桥', 'assets/icons/bank_longjiang.webp'),
    ('八达通', 'assets/icons/app_octopus.webp'),
    // Reward+ / 汇丰 Reward+ 共用积分专属图；放在「汇丰」泛词之前
    ('reward+', 'assets/icons/app_hsbcrewards.webp'),
    ('rewards', 'assets/icons/app_hsbcrewards.webp'),
    // 中信银行(国际) / 信银国际：老数据里同时存在这两种写法
    ('中信银行(国际)', 'assets/icons/bank_zhongxinguoji.webp'),
    ('中信银行（国际）', 'assets/icons/bank_zhongxinguoji.webp'),
    ('信银国际', 'assets/icons/bank_zhongxinguoji.webp'),
    ('汇丰', 'assets/icons/bank_huifeng.webp'),
    ('hsbc', 'assets/icons/bank_huifeng.webp'),
    ('招商', 'assets/icons/bank_zhaoshang.webp'),
    ('招行', 'assets/icons/bank_zhaoshang.webp'),
    ('工商银行', 'assets/icons/bank_gongshang.webp'),
    ('工行', 'assets/icons/bank_gongshang.webp'),
    ('建设银行', 'assets/icons/bank_jianshe.webp'),
    ('建行', 'assets/icons/bank_jianshe.webp'),
    ('农业银行', 'assets/icons/bank_nongye.webp'),
    ('农行', 'assets/icons/bank_nongye.webp'),
    ('中国银行', 'assets/icons/bank_zhongguo.webp'),
    ('交通银行', 'assets/icons/bank_jiaotong.webp'),
    ('交行', 'assets/icons/bank_jiaotong.webp'),
    ('中信', 'assets/icons/bank_zhongxin.webp'),
    ('浦发', 'assets/icons/bank_pufa.webp'),
    ('民生', 'assets/icons/bank_minsheng.webp'),
    ('兴业', 'assets/icons/bank_xingye.webp'),
    ('光大', 'assets/icons/bank_guangda.webp'),
    ('平安', 'assets/icons/bank_pingan.webp'),
    ('邮储', 'assets/icons/bank_youzheng.webp'),
    ('邮政', 'assets/icons/bank_youzheng.webp'),
    ('广发', 'assets/icons/bank_guangfa.webp'),
    ('华夏', 'assets/icons/bank_huaxia.webp'),
  ];
  for (final (key, asset) in pairs) {
    if (n.contains(key)) return asset;
  }
  return icon;
}
