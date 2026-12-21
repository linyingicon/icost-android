import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/avatar.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/features/backup_sync/presentation/pages/cloud_login_page.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 账号中心：从「我的」顶部头像卡进入。
/// 聚合个人资料（头像/昵称/签名 + 记账统计）、云账号登录态、云服务入口。
/// 顶部头像即统一账号入口：未登录点击去登录，已登录点击弹出头像菜单（上传/拍照/移除/退出）。
/// 云同步与在线热更新共用同一份 CloudBase 登录态。
class AccountPage extends StatefulWidget {
  final AppController controller;
  const AccountPage({super.key, required this.controller});

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Store get _store => widget.controller.store!;
  bool get _logged => _store.cloudbaseMap()['loggedIn'] == true;
  String get _user => _store.cloudUsername();
  String get _avatarPath => _store.state.profile.avatarPath;
  bool get _wechatBound => _store.wechatBound;
  String get _wechatId => _store.wechatId();

  Future<void> _openLogin() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CloudLoginPage(controller: widget.controller),
    ));
    _refresh();
  }

  /// 退出前先把本机全部数据同步到云端；同步失败只提示，不阻塞退出。
  Future<void> _logout() async {
    if (_loggingOut) return;
    _loggingOut = true;
    showAppToast(context, '正在同步全部数据…');
    final r = await widget.controller.syncAllBeforeLogout();
    if (!mounted) return;
    if (r.ok) {
      final n = DateTime.now();
      String p(int v) => v.toString().padLeft(2, '0');
      final at =
          '${n.year}-${p(n.month)}-${p(n.day)} ${p(n.hour)}:${p(n.minute)}';
      _store.setCloudBase(<String, dynamic>{
        'lastAt': at,
        'lastInfo': '退出前自动同步 · ${_store.state.records.length} 条',
      });
    }
    _store.setCloudBase(<String, dynamic>{'loggedIn': false});
    widget.controller.commit();
    _loggingOut = false;
    _refresh();
    showAppToast(context, r.ok ? '已同步全部数据并退出登录' : '自动同步失败：${r.message}，已退出登录');
  }

  /// 统一账号入口：未登录 → 登录页；已登录 → 头像菜单。
  void _onAvatarTap() {
    if (!_logged) {
      _openLogin();
    } else {
      _showAvatarSheet();
    }
  }

  /// 已登录时的头像菜单：上传头像 / 移除头像（退出登录已移到页面主体）。
  void _showAvatarSheet() {
    showOptionDialog<void>(
        context: context,
        bare: true,
        builder: (ctx) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        _sheetAction(ctx, Icons.photo_library_outlined, '上传头像',
                            '从相册选择一张照片', () {
                          Navigator.pop(ctx);
                          _pickAvatar(ImageSource.gallery);
                        }),
                        if (_avatarPath.isNotEmpty) const SizedBox(height: 6),
                        if (_avatarPath.isNotEmpty)
                          _sheetAction(
                              ctx, Icons.delete_outline, '移除头像', '恢复为默认头像', () {
                            Navigator.pop(ctx);
                            _removeAvatar();
                          }, danger: true),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
                    child: SheetCancelButton(
                        solid: true, onTap: () => Navigator.pop(ctx)),
                  ),
                ],
              ),
            ));
  }

  Widget _sheetAction(BuildContext ctx, IconData icon, String title, String sub,
      VoidCallback onTap,
      {bool danger = false}) {
    return SheetOptionCard(
      icon: icon,
      title: title,
      subtitle: sub,
      danger: danger,
      fullWidth: true,
      solid: true,
      onTap: onTap,
    );
  }

  Future<void> _pickAvatar(ImageSource source) async {
    final path = await AvatarService.pickAndSave(source);
    if (path == null) return;
    _store.state.profile.raw['avatarPath'] = path;
    widget.controller.commit();
    unawaited(widget.controller.flush());
    _refresh();
    if (mounted) {
      showAppToast(context, '头像已更新');
    }
  }

  Future<void> _removeAvatar() async {
    await AvatarService.remove(_avatarPath);
    _store.state.profile.raw.remove('avatarPath');
    widget.controller.commit();
    unawaited(widget.controller.flush());
    _refresh();
  }

  Future<void> _editName(String current) async {
    final v = await askText(context, '修改昵称', current, maxLength: 12);
    if (v == null || v.trim().isEmpty) return;
    _store.state.profile.raw['name'] = v.trim();
    widget.controller.commit();
    _refresh();
  }

  Future<void> _editSignature(String current) async {
    final v = await askText(context, '修改签名', current, maxLength: 30);
    if (v == null) return;
    _store.state.profile.raw['signature'] = v.trim();
    widget.controller.commit();
    _refresh();
  }

  /// 手输微信号：提交后写入本地资料并锁定，不可再修改。
  /// 微信一键 OAuth 登录逻辑已暂时停用，保留在 data/wechat_auth.dart 备查。
  Future<void> _inputWechat() async {
    if (_wechatBound) {
      await appConfirm(context, '微信号不可修改', '微信号提交后不可再修改，如需更换请联系客服。',
          okText: '知道了', hideCancel: true, danger: false);
      return;
    }
    final v =
        await appAskText(context, '填写微信号', '', hint: '请输入你的微信号', maxLength: 40);
    if (v == null || v.trim().isEmpty) return;
    _store.setWechatId(v);
    widget.controller.commit();
    unawaited(widget.controller.flush());
    _refresh();
    if (mounted) {
      showAppToast(context, '微信号已保存，提交后不可修改');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _store.state.profile;
    final name = _store.accountDisplayName();
    final sign = profile.signature.isEmpty ? '让每一笔都有迹可循' : profile.signature;
    final recs = _store.currentLedgerRecords();
    final days = <String>{
      for (final r in recs)
        r.date.length >= 10 ? r.date.substring(0, 10) : r.date,
    };
    final streak = _streak(days);

    return IcosPage(
      title: '账号中心',
      children: [
        // 顶部资料大卡：头像即统一账号入口
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
          decoration: BoxDecoration(
              color: pal.surface, borderRadius: BorderRadius.circular(20)),
          child: Column(
            children: [
              GestureDetector(
                key: const Key('account-avatar'),
                onTap: _onAvatarTap,
                behavior: HitTestBehavior.opaque,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    userAvatar(60, shadow: true, imagePath: _avatarPath),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: pal.tint,
                          shape: BoxShape.circle,
                          border: Border.all(color: pal.surface, width: 2),
                        ),
                        child: Icon(
                          _logged ? Icons.camera_alt : Icons.person_add_alt_1,
                          size: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(name,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: pal.label)),
              const SizedBox(height: 4),
              Text(sign,
                  style: TextStyle(fontSize: 11.5, color: pal.secondary)),
              if (!_logged) ...[
                const SizedBox(height: 8),
                GestureDetector(
                  onTap: _openLogin,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                        color: pal.blueSoft,
                        borderRadius: BorderRadius.circular(12)),
                    child: Text(tr('点击头像登录账号'),
                        style: TextStyle(
                            fontSize: 11,
                            color: pal.tint,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  _stat('${days.length}', '记账天数'),
                  _divider(),
                  _stat('$streak', '连续天数'),
                  _divider(),
                  _stat('${recs.length}', '总笔数'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 登录行已合并到顶部头像，此处不再重复
        if (_logged) ...[
          groupTitle('账号状态'),
          card([
            optionRow(
              icon: Icons.cloud_done_outlined,
              iconColor: pal.tint,
              title: '已登录 $_user',
              right: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: pal.blueSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(tr('已登录'),
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: pal.tint)),
              ),
            ),
            optionRow(
              icon: Icons.logout,
              iconColor: pal.red,
              title: '退出登录',
              sub: '退出后本机账单数据仍保留',
              onTap: () async {
                final ok = await appConfirm(
                    context, '退出登录', '退出后本机账单数据仍保留，确定退出吗？',
                    okText: '退出', danger: true);
                if (ok == true) await _logout();
              },
            ),
          ]),
        ],

        // 个人资料
        groupTitle('个人资料'),
        card([
          optionRow(
            iconAsset: 'assets/icons/ui_avatar.webp',
            title: '昵称',
            sub: '显示在首页与分享卡片上',
            right: Text(name,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _editName(name),
          ),
          optionRow(
            icon: Icons.edit_outlined,
            title: '个性签名',
            right: Text(sign,
                style: TextStyle(fontSize: 11.5, color: pal.secondary)),
            onTap: () => _editSignature(sign),
          ),
        ]),

        // 第三方绑定 / 云服务：需登录账号后才可操作，未登录时隐藏
        if (_logged) ...[
          groupTitle('第三方绑定'),
          card([
            optionRow(
              icon: Icons.chat_bubble_outline,
              iconColor: pal.green,
              title: '微信号',
              sub: _wechatBound ? '$_wechatId · 提交后不可修改' : '填写你的微信号，提交后不可修改',
              right: Text(_wechatBound ? _wechatId : '未填写',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: _wechatBound ? pal.green : pal.secondary)),
              onTap: _inputWechat,
            ),
          ]),

          // 同步入口统一收口到「我的」页；账号中心不再重复放置
        ],

        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            tr('这是你在有数的唯一账号，身份、同步、热更新、在线更新通用；首次使用请先注册。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
          ),
        ),
      ],
    );
  }

  int _streak(Set<String> days) {
    var d = DateTime.now();
    String key(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    if (!days.contains(key(d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(key(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  Widget _stat(String v, String k) => Expanded(
        child: Column(
          children: [
            Text(v,
                style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: pal.label)),
            const SizedBox(height: 2),
            Text(k, style: TextStyle(fontSize: 10.5, color: pal.secondary)),
          ],
        ),
      );

  Widget _divider() => Container(width: 0.5, height: 22, color: pal.separator);
}
