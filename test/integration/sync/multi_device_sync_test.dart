import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';

AppController _c() {
  final d = jsonDecode(File('assets/sample_state.json').readAsStringSync())
      as Map<String, dynamic>;
  final c = AppController();
  c.replaceState(IcostState.fromJson(d));
  return c;
}

/// 基于当前 state 造一份整包文本，并可指定版本时间 / 记录数 / 是否带版本字段
String _pack(AppController c,
    {String? updatedAt, bool withVersion = true, String? note}) {
  final m = jsonDecode(c.exportJsonText()) as Map<String, dynamic>;
  if (withVersion) {
    m['syncMeta'] = {
      'updatedAt': updatedAt ?? '2026-01-01T00:00:00.000Z',
    };
  } else {
    m.remove('syncMeta');
  }
  if (note != null) m['profile']?['name'] = note;
  return jsonEncode(m);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('导出整包带 syncMeta.updatedAt 版本时间', () {
    final c = _c();
    // commit 落盘是 postFrame 回调，测试里直接调用 setSyncUpdatedAt 验证序列化
    c.store!.state.setSyncUpdatedAt('2026-12-07T10:00:00.000Z');
    final m = jsonDecode(c.exportJsonText()) as Map<String, dynamic>;
    expect(m['syncMeta']['updatedAt'], '2026-12-07T10:00:00.000Z');
  });

  test('云端版本更新 → 覆盖本机（新胜旧）', () async {
    final c = _c();
    c.store!.state.setSyncUpdatedAt('2026-12-01T00:00:00.000Z');
    final before = c.store!.state.records.length;
    final remote =
        _pack(c, updatedAt: '2026-12-07T00:00:00.000Z', note: '云端新数据');

    final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
    expect(pulled, isTrue, reason: '云端更新应覆盖本机');
    expect(c.store!.state.syncUpdatedAt, '2026-12-07T00:00:00.000Z');
    expect(c.store!.state.records.length, before);
  });

  test('本机版本更新 → 不覆盖（交由调用方上传）', () async {
    final c = _c();
    c.store!.state.setSyncUpdatedAt('2026-12-07T00:00:00.000Z');
    final remote = _pack(c, updatedAt: '2026-12-01T00:00:00.000Z');
    final oldNote = c.store!.state.profile.name;

    final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
    expect(pulled, isFalse);
    expect(c.store!.state.syncUpdatedAt, '2026-12-07T00:00:00.000Z');
    expect(c.store!.state.profile.name, oldNote);
  });

  test('老包无版本字段 → 不覆盖本机', () async {
    final c = _c();
    c.store!.state.setSyncUpdatedAt('2026-12-01T00:00:00.000Z');
    final remote = _pack(c, withVersion: false);
    final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
    expect(pulled, isFalse, reason: '老包无版本时不覆盖，避免误伤');
  });

  test('云端无数据 → 不覆盖', () async {
    final c = _c();
    expect(await c.applyRemoteIfNewer(null, channel: 'webdav'), isFalse);
    expect(await c.applyRemoteIfNewer('', channel: 'cloud'), isFalse);
  });

  test('覆盖后保留本机云同步登录态，不掉登录', () async {
    final c = _c();
    c.store!.state.setSyncUpdatedAt('2026-12-01T00:00:00.000Z');
    c.store!.setCloudBase({
      'username': 'me@example.com',
      'password': 'secret',
      'loggedIn': true,
      'env': 'env-123',
      'autoSync': true,
    });
    c.store!.setWebDav({
      'url': 'https://dav.example.com',
      'user': 'me',
      'pass': 'pw',
      'autoSync': true,
    });
    // 云端包是导出文本（会清空密码），模拟"恢复后凭据丢失"的场景
    final remote = _pack(c, updatedAt: '2026-12-07T00:00:00.000Z');

    final pulled = await c.applyRemoteIfNewer(remote, channel: 'cloud');
    expect(pulled, isTrue);
    // 本机凭据应被保留
    expect(c.store!.cloudbaseMap()['password'], 'secret');
    expect(c.store!.cloudbaseMap()['loggedIn'], true);
    expect(c.store!.webdavMap()['pass'], 'pw');
  });
}
