import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('首次启动的干净状态不含任何示例用户数据', () async {
    final c = AppController();
    final st = await c.buildFreshState();

    // 用户数据全部为空
    expect(st.records, isEmpty, reason: '不应带示例账单');
    expect(st.accounts, isEmpty, reason: '不应带示例账户');
    expect(st.tags, isEmpty, reason: '不应带示例标签');
    expect(st.templates, isEmpty, reason: '不应带示例模板');
    expect(st.savingPlans, isEmpty, reason: '不应带示例存钱计划');
    expect(st.periodic, isEmpty, reason: '不应带周期账单示例');
    expect(st.combos, isEmpty, reason: '不应带组合示例');

    // 默认分类作为记账骨架保留
    expect(st.categories, isNotEmpty, reason: '分类是记账骨架，应保留');
  });

  test('首次启动的干净状态不含内置演示账号密码', () async {
    final c = AppController();
    final st = await c.buildFreshState();
    final cb = st.settings.raw['cloudbase'] as Map;
    expect('${cb['username'] ?? ''}', '', reason: '不应内置默认账号');
    expect('${cb['password'] ?? ''}', '', reason: '不应内置默认密码');
    expect(cb['loggedIn'], false);
  });

  test('清空数据后重开仍是干净状态（无示例回流）', () async {
    final c = AppController();
    await c.resetAll();
    final st = c.state!;
    expect(st.records, isEmpty);
    expect(st.accounts, isEmpty);
    expect(st.categories, isNotEmpty);
  });
}
