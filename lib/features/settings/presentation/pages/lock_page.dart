import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/security/biometric.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 启动锁屏：设置了 4 位 PIN 后，冷启动与后台超过 60 秒回前台都需要解锁。
/// 忘记密码只能清空本机数据（账本不落云端，没有后门）。
class LockPage extends StatefulWidget {
  final AppController controller;
  final VoidCallback onUnlocked;

  const LockPage(
      {super.key, required this.controller, required this.onUnlocked});

  @override
  State<LockPage> createState() => _LockPageState();
}

class _LockPageState extends State<LockPage>
    with SingleTickerProviderStateMixin {
  final StringBuffer _input = StringBuffer();
  String? _error;
  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 320));

  String get _pin => widget.controller.state?.settings.pin ?? '';
  final BiometricAuth _biometric = SystemBiometricAuth();

  /// 开启了面容/触控解锁且设置了密码时，键盘左下角显示生物识别键。
  bool get _bio =>
      (widget.controller.state?.settings.faceId ?? false) && _pin.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (_bio) _tryBiometricOnOpen();
  }

  /// 进入锁屏时若开启了生物识别，直接发起一次验证（常见体验）。
  Future<void> _tryBiometricOnOpen() async {
    final ok = await _biometric.authenticate(localizedReason: '验证身份以解锁有数');
    if (ok && mounted) widget.onUnlocked();
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void _tap(String d) {
    if (_input.length >= 4) return;
    setState(() {
      _error = null;
      _input.write(d);
    });
    if (_input.length == 4) _check();
  }

  void _delete() {
    if (_input.isEmpty) return;
    final s = _input.toString();
    setState(() {
      _input.clear();
      _input.write(s.substring(0, s.length - 1));
      _error = null;
    });
  }

  Future<void> _check() async {
    final entered = _input.toString();
    if (entered == _pin) {
      widget.onUnlocked();
      return;
    }
    setState(() => _error = '密码错误，请重试');
    _input.clear();
    await _shake.forward(from: 0);
    if (mounted) setState(() {});
  }

  Future<void> _forgot() async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        backgroundColor: pal.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(tr('忘记密码？'),
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: pal.label)),
        content: Text(
          '账本仅存本机，无法找回密码。\n\n只能清空数据重来（账单、账户、预算全部删除，不可恢复）；有 JSON 备份可清空后导入。',
          style: TextStyle(fontSize: 13, height: 1.7, color: pal.secondary),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('取消'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('清空数据'),
                style: TextStyle(color: pal.red, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final again = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        backgroundColor: pal.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(tr('确认清空？'),
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: pal.label)),
        content: Text(tr('这一操作不可撤销。'),
            style: TextStyle(fontSize: 13, color: pal.secondary)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('再想想'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('确认清空'),
                style: TextStyle(color: pal.red, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (again != true) return;
    await widget.controller.clearAllData();
    if (mounted) widget.onUnlocked();
  }

  Future<void> _bioUnlock() async {
    final ok = await _biometric.authenticate(localizedReason: '验证身份以解锁有数');
    if (ok && mounted) {
      widget.onUnlocked();
    } else if (mounted) {
      setState(() => _error = '生物识别未通过，请使用密码');
    }
  }

  @override
  Widget build(BuildContext context) {
    final typed = _input.length;
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pal.tint,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.savings_outlined,
                  size: 32, color: Colors.white),
            ),
            const SizedBox(height: 14),
            Text(tr('有数'),
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: pal.label)),
            const SizedBox(height: 4),
            Text(_bio ? '密码或生物识别解锁' : '输入密码解锁',
                style: TextStyle(fontSize: 12, color: pal.secondary)),
            const SizedBox(height: 28),
            AnimatedBuilder(
              animation: _shake,
              builder: (context, child) {
                final t = _shake.value;
                final dx = math.sin(t * math.pi * 4) * (1 - t) * 10;
                return Transform.translate(offset: Offset(dx, 0), child: child);
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < 4; i++)
                    Container(
                      width: 13,
                      height: 13,
                      margin: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < typed ? pal.tint : Colors.transparent,
                        border: Border.all(
                          color: i < typed ? pal.tint : (pal.separator),
                          width: 1.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 18,
              child: Text(
                _error ?? '',
                style: TextStyle(fontSize: 12, color: pal.red),
              ),
            ),
            const Spacer(flex: 2),
            _keypad(),
            const SizedBox(height: 10),
            TextButton(
              onPressed: _forgot,
              child: Text(tr('忘记密码？'),
                  style: TextStyle(fontSize: 12.5, color: pal.secondary)),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _keypad() {
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [if (_bio) 'bio' else '', '0', 'del'],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 44),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final k in row)
                    SizedBox(width: 72, height: 58, child: _key(k)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _key(String k) {
    if (k.isEmpty) return const SizedBox.shrink();
    if (k == 'del') {
      return InkWell(
        onTap: _delete,
        borderRadius: BorderRadius.circular(16),
        child: Center(
            child: Icon(Icons.backspace_outlined, size: 22, color: pal.label)),
      );
    }
    if (k == 'bio') {
      return InkWell(
        onTap: _bioUnlock,
        borderRadius: BorderRadius.circular(16),
        child:
            Center(child: Icon(Icons.fingerprint, size: 26, color: pal.tint)),
      );
    }
    return InkWell(
      onTap: () => _tap(k),
      borderRadius: BorderRadius.circular(16),
      child: Center(
        child: Text(k,
            style: TextStyle(
                fontSize: 25, fontWeight: FontWeight.w500, color: pal.label)),
      ),
    );
  }
}
