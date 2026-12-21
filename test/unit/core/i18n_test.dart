import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

void main() {
  tearDown(() => syncLocale('zh-Hans'));

  test('i18n：默认简体原样返回', () {
    syncLocale('zh-Hans');
    expect(tr('取消'), '取消');
    expect(tr('账单'), '账单');
    expect(tr('未收录的文案'), '未收录的文案');
  });

  test('i18n：英文切换后翻译，未收录回退原文', () {
    syncLocale('en');
    expect(tr('取消'), 'Cancel');
    expect(tr('账单'), 'Bills');
    expect(tr('人民币'), 'CNY');
    expect(tr('未收录的文案'), '未收录的文案', reason: '未收录应回退原文，不出现空白');
  });

  test('i18n：繁体切换', () {
    syncLocale('zh-Hant');
    expect(tr('账单'), '帳單');
    expect(tr('资产'), '資產');
    expect(tr('删除'), '刪除');
  });

  test('i18n：新增高频界面文案已收录（英/繁均命中，不再回退中文）', () {
    syncLocale('en');
    expect(tr('个人资料'), 'Profile');
    expect(tr('使用模式'), 'Usage Mode');
    expect(tr('资产与存钱'), 'Assets & Savings');
    expect(tr('现金流预测'), 'Cash Flow Forecast');
    expect(tr('退款功能'), 'Refund Feature');
    expect(tr('选择图标'), 'Choose Icon');
    syncLocale('zh-Hant');
    expect(tr('个人资料'), '個人資料');
    expect(tr('使用模式'), '使用模式');
    expect(tr('资产与存钱'), '資產與存錢');
    expect(tr('选择图标'), '選擇圖標');
  });

  test('i18n：全量扩充分词精确命中', () {
    syncLocale('en');
    expect(tr('待办清单'), 'Todo list');
    expect(tr('充电转卖'), 'Charging resale');
    expect(tr('回本进度'), 'Break-even progress');
    expect(tr('云同步'), 'Cloud sync');
    expect(tr('确认删除'), 'Confirm delete');
    expect(tr('这期没有支出'), 'No spending this period');
    expect(tr('请选择账户'), 'Please select an account');
  });

  test('i18n：数字模板动态文案翻译并回填数字', () {
    syncLocale('en');
    expect(tr('已选 3 项'), '3 selected');
    expect(tr('第 5 期'), 'Period 5');
    expect(tr('连续 12 天'), '12-day streak');
    expect(tr('已用 80%'), '80% used');
    // 多个数字占位
    expect(tr('已选 2 / 10'), contains('2'));
  });

  test('i18n：带变量的字符串插值求值后仍能翻译', () {
    syncLocale('en');
    final count = 7;
    expect(tr('已选 $count 项'), '7 selected');
  });

  test('i18n：词级兜底对未整句收录的动态文案也尽量翻译', () {
    syncLocale('en');
    // 「Delete this bill? 」整句已收录；此处验证即便未收录，词级也能翻出主要词
    final s = tr('删除这笔账单？');
    expect(s.toLowerCase(), contains('delete'));
  });
}
