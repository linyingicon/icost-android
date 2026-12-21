import 'package:flutter/material.dart';

import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/data/datasources/cloudbase.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 注册页：创建有数账号（用户名 + 密码），可填昵称与邮箱。
/// 走云端注册代理函数（CloudBaseSignup），不要求登录。
class RegisterPage extends StatefulWidget {
  final AppController controller;

  /// 便于测试注入
  final CloudBaseSignup? signupClient;

  const RegisterPage({super.key, required this.controller, this.signupClient});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  final _nick = TextEditingController();
  final _email = TextEditingController();
  bool _busy = false;
  String _status = '';

  CloudBaseSignup? _client;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _pass2.dispose();
    _nick.dispose();
    _email.dispose();
    _client?.close();
    super.dispose();
  }

  Future<void> _register() async {
    if (_busy) return;
    final username = _user.text.trim();
    final password = _pass.text;
    final confirm = _pass2.text;
    final nick = _nick.text.trim();
    final email = _email.text.trim();

    if (username.isEmpty) {
      setState(() => _status = '请输入用户名');
      return;
    }
    if (username.length < 3 || username.length > 32) {
      setState(() => _status = '用户名需为 3-32 位字母、数字或下划线');
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9_]+$').hasMatch(username)) {
      setState(() => _status = '用户名只能包含字母、数字和下划线');
      return;
    }
    if (password.length < 8 || password.length > 32) {
      setState(() => _status = '密码需为 8-32 位');
      return;
    }
    if (password != confirm) {
      setState(() => _status = '两次输入的密码不一致');
      return;
    }
    if (email.isNotEmpty &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() => _status = '邮箱格式不正确');
      return;
    }

    setState(() {
      _busy = true;
      _status = '正在创建账号…';
    });

    final client = widget.signupClient ?? (CloudBaseSignup());
    _client = widget.signupClient == null ? client : null;
    final r = await client.signup(
      username: username,
      password: password,
      nickName: nick,
      email: email,
    );
    if (widget.signupClient == null) client.close();
    if (!mounted) return;

    if (r.ok) {
      // 记住刚注册的用户名，回填到登录页（不保存密码到额外字段）
      widget.controller.store?.setCloudBase(<String, dynamic>{
        'lastRegisteredUser': username,
      });
      widget.controller.commit();
      final ok = await appConfirm(
        context,
        '注册成功',
        '账号 $username 已创建，现在去登录吧。',
        okText: '去登录',
        danger: false,
        hideCancel: true,
      );
      if (!mounted) return;
      if (ok == true) Navigator.of(context).pop(true);
      setState(() => _busy = false);
    } else {
      setState(() {
        _busy = false;
        _status = r.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return IcosPage(
      title: '注册账号',
      children: [
        fieldHint('带 * 为必填。'),
        const SizedBox(height: 8),
        _field('用户名 *', _user, '3-32 位字母、数字或下划线'),
        const SizedBox(height: 10),
        _field('密码 *', _pass, '8-32 位', obscure: true),
        const SizedBox(height: 10),
        _field('确认密码 *', _pass2, '再输入一次密码', obscure: true),
        const SizedBox(height: 10),
        _field('昵称', _nick, '选填，显示在我的页面'),
        const SizedBox(height: 10),
        _field('邮箱', _email, '选填'),
        const SizedBox(height: 16),
        primaryButton(_busy ? '注册中…' : '注册', _busy ? () {} : _register),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(_status,
                style: TextStyle(fontSize: 12.5, color: pal.label)),
          ),
        ],
      ],
    );
  }

  Widget _field(String label, TextEditingController ctl, String hint,
          {bool obscure = false}) =>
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
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                  color: pal.surfaceAlt,
                  borderRadius: BorderRadius.circular(12)),
              child: TextField(
                controller: ctl,
                obscureText: obscure,
                style: TextStyle(fontSize: 14, color: pal.label),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(fontSize: 12.5, color: pal.chevron),
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      );
}
