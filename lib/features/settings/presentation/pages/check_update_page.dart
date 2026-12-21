import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/core/utils/app_install.dart';
import 'package:youshu_app/core/utils/check_update.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/widgets/dialogs/dialog.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 检查更新：只负责 App 新版本的检查、下载与安装，全部免登录。
/// 汇率 / 分类预设等配置保持手动，不在本页处理。
class CheckUpdatePage extends StatefulWidget {
  final AppController? controller;

  /// 便于测试注入
  final CheckUpdateService? service;
  final int? localCodeOverride;

  const CheckUpdatePage({
    super.key,
    this.controller,
    this.service,
    this.localCodeOverride,
  });

  @override
  State<CheckUpdatePage> createState() => _CheckUpdatePageState();
}

class _CheckUpdatePageState extends State<CheckUpdatePage> {
  late final CheckUpdateService _service;
  bool _owns = false;
  bool _busy = false;
  double _progress = 0;
  int _localCode = 0;
  String _localName = '';
  UpdateCheckResult? _result;
  String _status = '';

  @override
  void initState() {
    super.initState();
    if (widget.service != null) {
      _service = widget.service!;
    } else {
      _service = CheckUpdateService();
      _owns = true;
    }
    _loadLocal();
  }

  @override
  void dispose() {
    if (_owns) _service.close();
    super.dispose();
  }

  Future<void> _loadLocal() async {
    if (widget.localCodeOverride != null) {
      _localCode = widget.localCodeOverride!;
    } else {
      final v = await AppInstaller.appVersion();
      _localCode = (v?['code'] as num?)?.toInt() ?? 0;
      _localName = '${v?['name'] ?? ''}';
    }
    if (mounted) setState(() {});
  }

  Future<void> _check() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = null;
      _status = '正在检查…';
    });
    final r = await _service.check(
      localCode: _localCode,
      localConfigVersion: 0, // 配置更新保持手动，本页不检查也不显示
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = r;
      if (!r.ok) {
        _status = r.message;
      } else if (r.appUpdate) {
        _status = '发现新版本 v${r.release?.versionName ?? ''}';
      } else {
        _status = '已是最新版了';
      }
    });
  }

  /// 下载并安装 App（公开 url，免登录）
  Future<void> _downloadAndInstall() async {
    final rel = _result?.release;
    if (rel == null || _busy) return;
    setState(() {
      _busy = true;
      _progress = 0;
      _status = '正在下载安装包…';
    });
    final r = await _service.downloader.download(
      rel,
      localCode: _localCode,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (!mounted) return;
    if (!r.ok || r.apkPath == null) {
      setState(() {
        _status = r.message;
        _busy = false;
      });
      return;
    }
    final canInstall = await AppInstaller.canInstall();
    if (!mounted) return;
    if (!canInstall) {
      final go = await appConfirm(
        context,
        '需要安装权限',
        '需允许安装未知来源应用，请在系统设置里打开后返回。',
        okText: '去设置',
        cancelText: '稍后',
        danger: false,
      );
      if (go == true) {
        await AppInstaller.openInstallSettings();
        // 打开系统设置期间页面可能已被关闭；返回后不能再 setState。
        if (!mounted) return;
        setState(() {
          _status = '已打开系统设置，开启「允许安装未知应用」后返回重试。';
          _busy = false;
        });
      } else {
        setState(() {
          _status = '下载完成但未安装：${r.apkPath}。开启安装权限后可重新安装。';
          _busy = false;
        });
      }
      return;
    }
    final err = await AppInstaller.install(r.apkPath!);
    if (err == null) AppInstaller.restartWhenUpdated(_localCode);
    if (!mounted) return;
    setState(() {
      _status = err ?? '已调起安装程序，装完从桌面重新打开即可。';
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return IcosPage(
      title: '检查更新',
      children: [
        fieldHint('更新不会改动账单数据。'),
        groupTitle('版本信息'),
        card([
          optionRow(
            icon: Icons.info_outline,
            title: '当前 App 版本',
            sub: '本机安装版本',
            right: Text(_localCode > 0 ? 'v$_localName ($_localCode)' : '读取中…',
                style: TextStyle(fontSize: 13, color: pal.secondary)),
          ),
          if (r != null && r.release != null)
            optionRow(
              icon: Icons.cloud_download_outlined,
              title: '云端 App 版本',
              sub: r.release!.sizeLabel.isNotEmpty
                  ? '安装包 ${r.release!.sizeLabel}'
                  : '最新版本',
              right: Text(
                  'v${r.release!.versionName} (${r.release!.versionCode})',
                  style: TextStyle(fontSize: 13, color: pal.secondary)),
            ),
        ]),
        if (r != null && r.release != null && r.release!.notes.isNotEmpty) ...[
          groupTitle('更新说明'),
          card([
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Text(r.release!.notes,
                  style: TextStyle(
                      fontSize: 12.5, color: pal.label, height: 1.55)),
            ),
          ]),
        ],
        if (_status.isNotEmpty) ...[
          groupTitle('状态'),
          card([
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Text(_status,
                  style:
                      TextStyle(fontSize: 12.5, color: pal.tint, height: 1.5)),
            ),
          ]),
        ],
        if (_busy && _progress > 0) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: pal.tint,
              backgroundColor: pal.surfaceAlt,
            ),
          ),
        ],
        const SizedBox(height: 12),
        _busy
            ? const Center(
                child: Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(strokeWidth: 2.2)))
            : Column(
                children: [
                  primaryButton('检查更新', _check),
                  if (r != null && r.appUpdate) ...[
                    const SizedBox(height: 10),
                    secondaryButton('下载并安装新版本', _downloadAndInstall),
                  ],
                ],
              ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            tr('优先用增量包省流量，失败自动回退完整包；需允许安装未知来源，账单数据不会清除。'),
            style: TextStyle(fontSize: 11, color: pal.tertiary, height: 1.5),
          ),
        ),
      ],
    );
  }
}
