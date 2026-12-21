import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/core/backup/backup_service.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/datasources/webdav.dart';

Map<String, dynamic> _fixture() =>
    jsonDecode(File('test/fixtures/state.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late Store store;

  setUp(() {
    store = Store(IcostState.fromJson(_fixture()));
  });

  test('导出 JSON 去掉解锁凭据，其余字段与 state 一致', () {
    store.state.settings.raw['pin'] = '1234';
    store.state.settings.raw['password'] = true;
    store.state.settings.raw['faceId'] = true;
    final text = Exporter.json(store.state);
    final back = jsonDecode(text) as Map<String, dynamic>;
    final settings = back['settings'] as Map<String, dynamic>;
    expect(settings['pin'], '');
    expect(settings['password'], false);
    expect(settings['faceId'], false);
    expect((back['records'] as List).length, store.state.records.length);
    expect((back['accounts'] as List).length, store.state.accounts.length);
    // 导出再解析回 state，金额口径不变
    final re = Store(IcostState.fromJson(back));
    expect(re.accountTotals().net, store.accountTotals().net);
  });

  test('导出 CSV：BOM + 全字段引号 + 首行列名', () {
    final csv = Exporter.csv(store);
    expect(csv.startsWith('\uFEFF'), true);
    final lines = csv.substring(1).split('\r\n');
    expect(lines.first, '"日期","类型","分类","金额","币种","折合¥","账户","备注","账本"');
    expect(lines.length, store.currentLedgerRecords().length + 1);
    expect(lines.last.startsWith('"'), true);
  });

  test('导入校验：缺 records 的文件被拒绝', () {
    expect(Exporter.parse('{"accounts":[]}'), isNull);
    expect(Exporter.parse('not json'), isNull);
    final ok = Exporter.parse(Exporter.json(store.state));
    expect(ok, isNotNull);
    expect(ok!.records.length, store.state.records.length);
  });

  test('预算写入：月预算取整到分，分类预算 0 表示取消', () {
    store.setBudgetMonthly(3000.005);
    expect(store.state.budget.monthly, 3000.01);
    expect(store.state.budget.enabled, true);
    store.setCategoryBudget('food', 500);
    expect(store.state.categoryBudget['food'], 500);
    store.setCategoryBudget('food', 0);
    expect(store.state.categoryBudget.containsKey('food'), false);
  });

  test('手动汇率优先于内置汇率', () {
    final before = store.rateOf('USD');
    store.setRate('USD', 7.2);
    expect(store.rateOf('USD'), 7.2);
    expect(store.rateOf('USD'), isNot(before));
    // 1 USD 折 CNY
    expect(store.convert(100, 'USD', 'CNY'), 720.0);
  });

  test('WebDAV 地址拼接：自动补 https、去重斜杠、备份文件放进 iCost 文件夹', () {
    final cfg = WebDavConfig(
        url: 'dav.example.com/remote.php/dav/files/me/',
        user: 'u',
        pass: 'p',
        path: '/icost-sync.json');
    expect(
        cfg.folderUrl, 'https://dav.example.com/remote.php/dav/files/me/iCost');
    expect(cfg.fileUrl,
        'https://dav.example.com/remote.php/dav/files/me/iCost/icost-sync.json');
    expect(cfg.legacyFileUrl,
        'https://dav.example.com/remote.php/dav/files/me/icost-sync.json');
    expect(cfg.headers['Authorization'], startsWith('Basic '));
    final empty = WebDavConfig(url: '', user: '', pass: '', path: '');
    expect(empty.fileUrl, '');
    expect(empty.headers.containsKey('Authorization'), false);
  });
}
