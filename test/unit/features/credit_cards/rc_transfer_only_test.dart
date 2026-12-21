import 'package:flutter_test/flutter_test.dart';
import '../../../source_reader.dart';

/// Reward+（type='rc'）积分账户的记一笔规则：
/// - 仅「转账」可选（积分转入 / 转出往来）；
/// - 支出、收入、报销到账、存钱存入、应收应付收付款均不可选；
/// - 积分始终可通过「改积分」入口手动修改；
/// - 数据层对历史手动积分记录的兼容显示逻辑保留不动。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String src(String p) => readDartWithParts(p);

  test('公共账户选择器默认排除 rc，但可通过 allowRc 放行', () {
    final s =
        src('lib/features/accounts/presentation/widgets/account_picker.dart');
    expect(s, contains('bool allowRc = false'));
    expect(s, contains('where((a) => allowRc || a.type != \'rc\')'));
  });

  test('记账编辑器：转账放行 rc，收支排除', () {
    final s = src('lib/features/records/presentation/pages/editor_page.dart');
    // 筛选：仅转账放行 rc
    expect(s, contains("(_type == 'transfer' || a.type != 'rc')"));
    // 调用公共选择器时按转账类型传 allowRc
    expect(s, contains("allowRc: _type == 'transfer'"));
  });

  test('报销到账账户仍排除 rc', () {
    final s =
        src('lib/features/automation/presentation/pages/claim_setup.dart');
    expect(s, contains("!a.hidden && a.type != 'rc'"));
  });

  test('存钱存入账户仍排除 rc', () {
    final s = src(
        'lib/features/assets/presentation/pages/saving_plan_form_page.dart');
    expect(s, contains("a.id != 'saving' && !a.hidden && a.type != 'rc'"));
  });

  test('应收应付收付款账户仍排除 rc', () {
    final s =
        src('lib/features/assets/presentation/pages/receivable_page.dart');
    expect(s, contains("a.type != 'rc' &&"));
  });

  test('手动改积分入口仍在（不能误删）', () {
    final bills =
        src('lib/features/records/presentation/pages/bills_page.dart');
    final detail =
        src('lib/features/records/presentation/pages/record_detail_page.dart');
    final acc =
        src('lib/features/accounts/presentation/pages/accounts_page.dart');
    expect(bills, contains("label: '改积分'"));
    expect(detail, contains("'修改积分'"));
    expect(acc, contains("'调整积分余额'"));
  });
}
