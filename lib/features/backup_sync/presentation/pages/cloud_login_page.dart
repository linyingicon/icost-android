import 'package:flutter/material.dart';

import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_picker.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/backup_password.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/register_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 账号登录页：从「账号中心」进入，登录 CloudBase 账号。
/// 这是 App 唯一账号：登录态写入 settings.cloudbase（loggedIn / username），
/// 顶部身份、跨设备同步、在线热更新、在线更新全部复用这一份登录态。
///
/// 界面只保留「账号 + 密码」两项，环境 ID 内置（kDefaultCloudEnv），
/// 并提供「注册账号」入口跳到注册页。
class CloudLoginPage extends StatefulWidget {
  final AppController controller;
  const CloudLoginPage({super.key, required this.controller});

  @override
  State<CloudLoginPage> createState() => _CloudLoginPageState();
}

class _CloudLoginPageState extends State<CloudLoginPage> {
  late final TextEditingController _user;
  late final TextEditingController _pass;
  bool _busy = false;
  bool _showPass = false;
  String _status = '';

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final cb = c.store?.cloudbaseMap() ?? <String, dynamic>{};
    final logged = cb['loggedIn'] == true;
    // 不预填内置默认账号；仅真正登录过时回填用户自己的账号，密码一律不回填（明文安全）
    final rememberedUser = logged ? '${cb['username'] ?? ''}' : '';
    _user = TextEditingController(text: rememberedUser);
    _pass = TextEditingController();
    _status = logged ? '已登录：$rememberedUser' : '';
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  CloudBaseConfig get _cfg => CloudBaseConfig(
        env: kDefaultCloudEnv,
        username: _user.text.trim(),
        password: _pass.text,
        deviceId: c.store?.cloudbaseDeviceId() ?? 'icost-device',
        region: 'cn',
      );

  Future<void> _login() async {
    if (!kCloudBaseEnabled) {
      setState(() => _status = kCloudBaseDisabledMessage);
      return;
    }
    if (_busy) return;
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _status = '先填账号和密码');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在登录…';
    });
    final client = CloudBaseClient(_cfg);
    final r = await client.test();
    if (!mounted) {
      client.close();
      return;
    }
    if (!r.ok) {
      client.close();
      setState(() {
        _busy = false;
        _status = r.message;
      });
      return;
    }

    // 登录成功：先写入登录态，再询问是否用云端数据覆盖本机
    c.store?.setCloudBase({
      'env': kDefaultCloudEnv,
      'username': _user.text.trim(),
      'password': _pass.text,
      'region': 'cn',
      'loggedIn': true,
    });
    c.commit();

    final list = await client.listBackups();
    client.close();
    if (!mounted) return;

    final localCount = c.store?.state.records.length ?? 0;
    if (!list.ok || list.backups.isEmpty) {
      setState(() {
        _busy = false;
        _status = '登录成功，云端暂无备份 · 当前使用本机数据';
      });
      Navigator.of(context).pop(true);
      return;
    }

    // 登录后明确选择数据来源：默认使用本机，避免一登录就被云端覆盖
    final useCloud = await showAppSheet<bool>(
        context: context,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Text(tr('使用哪份数据？'),
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: pal.label)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(tr('默认保留本机数据，之后可在云同步里恢复云端备份'),
                        style: TextStyle(fontSize: 11.5, color: pal.secondary)),
                  ),
                  pickRow(
                    icon: Icons.phone_iphone,
                    iconColor: pal.tint,
                    title: '使用本机数据',
                    sub: '当前 $localCount 条记录（默认）',
                    selected: true,
                    onTap: () => Navigator.pop(ctx, false),
                  ),
                  pickRow(
                    icon: Icons.cloud_outlined,
                    iconColor: pal.green,
                    title: '使用云端数据',
                    sub:
                        '最近备份 ${fmtBackupAt(list.backups.first.at)} · ${list.backups.first.records} 条',
                    selected: false,
                    onTap: () => Navigator.pop(ctx, true),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ));
    if (!mounted) return;
    if (useCloud != true) {
      setState(() {
        _busy = false;
        _status = '已登录 · 当前使用本机数据（$localCount 条）';
      });
      Navigator.of(context).pop(true);
      return;
    }

    // 多份备份时先让用户手动选一份；只有一份时直接用最近一份
    int picked = 0;
    if (list.backups.length > 1) {
      final choice = await showCloudBackupPicker(
        context,
        list.backups,
        title: '选择云端备份',
        cancelText: '取消',
      );
      if (!mounted) return;
      if (choice == null) {
        setState(() {
          _busy = false;
          _status = '已登录 · 当前使用本机数据';
        });
        Navigator.of(context).pop(true);
        return;
      }
      picked = choice;
    }

    final bk = list.backups[picked];
    if (!mounted) return;
    final parsed = await decodeBackupTextWithPrompt(context, c, bk.payload);
    if (!mounted) return;
    if (parsed == null) {
      setState(() {
        _busy = false;
        _status = '登录成功；所选备份无法识别，当前使用本机数据';
      });
      Navigator.of(context).pop(true);
      return;
    }

    final go = await appConfirm(
      context,
      '确认恢复云端数据',
      '将用 ${fmtBackupAt(bk.at)} 的备份（${bk.records} 条记录）覆盖本机。\n'
          '覆盖前会自动生成 .bak 快照。',
      okText: '恢复云端',
      cancelText: '取消',
      danger: false,
    );
    if (!mounted) return;

    if (go == true) {
      c.replaceState(parsed, keepSecurity: true);
      // 云端备份里的登录态可能已过期，恢复后重新写入当前账号，避免刚同步完就掉登录
      c.store?.setCloudBase({
        'env': kDefaultCloudEnv,
        'username': _user.text.trim(),
        'password': _pass.text,
        'region': 'cn',
        'loggedIn': true,
      });
      c.markSyncedNow(info: '登录后从云端同步 ${parsed.records.length} 条');
      setState(() {
        _busy = false;
        _status = '已登录 · 当前使用云端数据（${parsed.records.length} 条）';
      });
    } else {
      setState(() {
        _busy = false;
        _status = '已登录 · 继续使用本机数据';
      });
    }
    Navigator.of(context).pop(true);
  }

  /// 退出前先同步全部数据；失败只提示，不阻塞退出。
  Future<void> _logout() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在同步全部数据…';
    });
    final r = await c.syncAllBeforeLogout();
    if (!mounted) return;
    if (r.ok) {
      final n = DateTime.now();
      String p(int v) => v.toString().padLeft(2, '0');
      final at =
          '${n.year}-${p(n.month)}-${p(n.day)} ${p(n.hour)}:${p(n.minute)}';
      c.store?.setCloudBase(<String, dynamic>{
        'lastAt': at,
        'lastInfo': '退出前自动同步 · ${c.store?.state.records.length ?? 0} 条',
      });
    }
    c.store?.setCloudBase(<String, dynamic>{'loggedIn': false});
    c.commit();
    setState(() {
      _busy = false;
      _status = r.ok ? '已同步全部数据并退出登录' : '自动同步失败：${r.message}，已退出登录';
    });
  }

  Future<void> _goRegister() async {
    if (!kCloudBaseEnabled) {
      setState(() => _status = kCloudBaseDisabledMessage);
      return;
    }
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => RegisterPage(controller: c)),
    );
    if (!mounted || result != true) return;
    // 注册成功后回填账号，光标留在密码框，方便直接登录
    final cb = c.store?.cloudbaseMap() ?? <String, dynamic>{};
    final registeredUser = '${cb['lastRegisteredUser'] ?? ''}';
    if (registeredUser.isNotEmpty) {
      setState(() {
        _user.text = registeredUser;
        _status = '注册成功，请输入密码登录';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final logged = c.store?.cloudbaseMap()['loggedIn'] == true;
    return IcosPage(
      title: '账号登录',
      children: [
        _intro(),
        if (!kCloudBaseEnabled) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: pal.blueSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              '$kCloudBaseDisabledMessage：登录与注册暂时不可用，已有云端数据保留。',
              style: TextStyle(fontSize: 12, color: pal.tint, height: 1.5),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _fieldCard('账号', _user, '用户名'),
        const SizedBox(height: 10),
        _fieldCard('密码', _pass, '密码', isPassword: true),
        const SizedBox(height: 16),
        _primaryButton(
            _busy ? '登录中…' : (logged ? '重新登录' : '登录'), _busy ? null : _login),
        const SizedBox(height: 10),
        _ghostButton('注册账号', _busy ? null : _goRegister),
        if (logged) ...[
          const SizedBox(height: 10),
          _ghostButton('退出登录', _logout),
        ],
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child:
              Text(_status, style: TextStyle(fontSize: 12.5, color: pal.label)),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            tr('账号用于跨设备同步与在线更新。没有账号？点「注册账号」即可创建。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.6),
          ),
        ),
      ],
    );
  }

  Widget _intro() => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: pal.blueSoft, borderRadius: BorderRadius.circular(10)),
              child: Icon(Icons.cloud_outlined, size: 19, color: pal.tint),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('登录一个账号，处处通用'),
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: pal.label)),
                  const SizedBox(height: 3),
                  Text(tr('身份、同步、在线更新共用此账号；换设备登录同账号即可恢复整包数据。'),
                      style: TextStyle(
                          fontSize: 11, color: pal.secondary, height: 1.5)),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _ghostButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: onTap == null ? pal.secondary : pal.label)),
        ),
      );

  Widget _primaryButton(String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: onTap == null ? pal.surfaceAlt : pal.tint,
              borderRadius: BorderRadius.circular(14)),
          child: Text(label,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: onTap == null ? pal.secondary : Colors.white)),
        ),
      );

  Widget _fieldCard(String label, TextEditingController ctl, String hintText,
          {bool isPassword = false}) =>
      Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
            const SizedBox(height: 8),
            Container(
              height: 44,
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctl,
                      obscureText: isPassword && !_showPass,
                      maxLines: 1,
                      textAlignVertical: TextAlignVertical.center,
                      // 键盘弹出时给足滚动余量，密码框不会被顶到屏幕边缘
                      scrollPadding: const EdgeInsets.only(bottom: 140),
                      style: TextStyle(fontSize: 14, color: pal.label),
                      decoration: InputDecoration(
                        hintText: hintText,
                        hintStyle:
                            TextStyle(fontSize: 12.5, color: pal.chevron),
                        isDense: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  if (isPassword)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints.tightFor(width: 36, height: 36),
                      tooltip: _showPass ? '隐藏密码' : '显示密码',
                      icon: Icon(
                        _showPass
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 19,
                        color: pal.secondary,
                      ),
                      onPressed: () => setState(() => _showPass = !_showPass),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
}
