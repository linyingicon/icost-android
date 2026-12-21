import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/security/biometric.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';
// requestImmediateLock：触发全局锁屏（对齐 Web App.lock()）

/// 密码保护：4 位数字密码 + 生物识别 + 立即锁定
class PasswordPage extends StatefulWidget {
  final AppController controller;
  const PasswordPage({super.key, required this.controller});

  @override
  State<PasswordPage> createState() => _PasswordPageState();
}

class _PasswordPageState extends State<PasswordPage> {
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

  void _refresh() => setState(() {});

  void _toast(String msg) => showAppToast(context, msg);

  final BiometricAuth _biometric = SystemBiometricAuth();

  /// 开启生物识别：先确认设备支持并已录入，再用一次真实验证确认用户本人，
  /// 成功后才写入 faceId（避免开启后点了没反应）。
  Future<void> _toggleBio(bool v) async {
    final c = widget.controller;
    final s = c.store!.state.settings.raw;
    if (!v) {
      s['faceId'] = false;
      c.commit();
      _refresh();
      _toast('已关闭生物识别解锁');
      return;
    }
    final available = await _biometric.isAvailable();
    final enrolled = await _biometric.hasEnrolled();
    if (!available || !enrolled) {
      _toast('当前设备不支持或未录入指纹/面容');
      return;
    }
    final ok = await _biometric.authenticate(localizedReason: '验证以开启生物识别解锁');
    if (!ok) {
      _toast('验证未通过，未开启');
      return;
    }
    s['faceId'] = true;
    c.commit();
    _refresh();
    _toast('已开启生物识别解锁');
  }

  Future<String?> _askPin(String title, {String placeholder = '4 位数字'}) async {
    final ctl = TextEditingController();
    final v = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        title: Text(title, style: const TextStyle(fontSize: 16)),
        content: TextField(
          controller: ctl,
          obscureText: true,
          maxLength: 4,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: placeholder),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('取消'))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
              child: Text(tr('确定'))),
        ],
      ),
    );
    return v;
  }

  Future<void> _toggle(bool v) async {
    final c = widget.controller;
    final s = c.store!.state.settings.raw;
    if (v) {
      if ('${s['pin'] ?? ''}'.isNotEmpty) {
        s['password'] = true;
        c.commit();
        _refresh();
        _toast('密码保护已开启');
        return;
      }
      final pin = await _askPin('设置 4 位密码');
      if (pin == null || !RegExp(r'^\d{4}$').hasMatch(pin)) {
        _refresh();
        _toast('请输入 4 位数字');
        return;
      }
      if (!mounted) return;
      final again = await _askPin('确认密码', placeholder: '再次输入 4 位数字');
      if (again != pin) {
        _refresh();
        _toast('两次输入不一致');
        return;
      }
      s['pin'] = pin;
      s['password'] = true;
      c.commit();
      _refresh();
      _toast('密码保护已开启');
    } else {
      final pin = await _askPin('验证当前密码', placeholder: '请输入当前密码');
      if (pin == null) {
        _refresh();
        return;
      }
      if (pin != '${s['pin'] ?? ''}') {
        _refresh();
        _toast('密码错误');
        return;
      }
      s['pin'] = '';
      s['password'] = false;
      s['faceId'] = false;
      c.commit();
      _refresh();
      _toast('密码保护已关闭');
    }
  }

  Future<void> _changePin() async {
    final c = widget.controller;
    final s = c.store!.state.settings.raw;
    final old = await _askPin('验证当前密码', placeholder: '请输入当前密码');
    if (old != '${s['pin'] ?? ''}') {
      _toast('密码错误');
      return;
    }
    if (!mounted) return;
    final pin = await _askPin('设置新密码');
    if (pin == null || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      _toast('请输入 4 位数字');
      return;
    }
    s['pin'] = pin;
    c.commit();
    _refresh();
    _toast('密码已更新');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    final st = store.state.settings;
    final hasPin = st.pin.isNotEmpty;

    return IcosPage(
      title: '密码保护',
      children: [
        card([
          optionRow(
            icon: Icons.lock_outline,
            title: '打开应用时验证',
            right: icosSwitch(st.passwordOn, _toggle),
          ),
          if (hasPin)
            optionRow(
              icon: Icons.key_outlined,
              title: '修改密码',
              sub: '需要先验证当前密码',
              onTap: _changePin,
            ),
          optionRow(
            icon: Icons.face_outlined,
            title: '面容 / 触控解锁',
            sub: hasPin ? '解锁时可用指纹或面容，失败回退密码' : '需先开启 4 位密码保护',
            right: hasPin
                ? icosSwitch(st.faceId, _toggleBio)
                : Text(tr('需先设密码'),
                    style: TextStyle(fontSize: 11.5, color: pal.tertiary)),
          ),
          if (hasPin)
            optionRow(
              icon: Icons.schedule,
              title: '立即锁定',
              sub: '马上验证密码',
              onTap: () {
                requestImmediateLock();
                _toast('已锁定，请验证密码');
              },
            ),
        ]),
        fieldHint('密码仅存本机，忘记无法找回；后台 30 秒自动锁定。'),
      ],
    );
  }
}
