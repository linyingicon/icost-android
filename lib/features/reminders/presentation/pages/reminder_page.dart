import 'package:flutter/material.dart';

import 'package:youshu_app/app/app_controller.dart';
import 'package:youshu_app/features/reminders/data/notifications.dart';
import 'package:youshu_app/shared/widgets/common.dart';
import 'package:youshu_app/shared/theme/app_colors.dart';
import 'package:youshu_app/shared/localization/i18n.dart';

/// 记账提醒：每日固定时间提醒
class ReminderPage extends StatefulWidget {
  final AppController controller;
  const ReminderPage({super.key, required this.controller});

  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage> {
  bool _enabled = false;
  int _hour = 21;
  int _minute = 0;
  bool _init = false;
  final _hourCtl = TextEditingController(text: '21');
  final _minCtl = TextEditingController(text: '00');
  // 月度报告提醒
  bool _mrEnabled = false;
  int _mrDay = 1;
  int _mrHour = 9;
  int _mrMinute = 0;
  final _mrDayCtl = TextEditingController(text: '01');
  final _mrHourCtl = TextEditingController(text: '09');
  final _mrMinCtl = TextEditingController(text: '00');
  // 消费异常预警
  bool _spikeEnabled = false;
  int _spikePct = 50;
  final _spikePctCtl = TextEditingController(text: '50');
  // 券包到期提醒（默认开启，settings.raw['benefitExpiryRemind'] == false 才关闭）
  bool _expiryEnabled = true;
  // P2 D3 / D5：信用卡还款提醒、分期每期提醒（默认开启）
  bool _creditRepayEnabled = true;
  bool _installmentEnabled = true;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    _hourCtl.dispose();
    _minCtl.dispose();
    _mrDayCtl.dispose();
    _mrHourCtl.dispose();
    _mrMinCtl.dispose();
    _spikePctCtl.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _load() {
    if (_init) return;
    _init = true;
    final rm = widget.controller.store?.state.settings.reminder ??
        const <String, dynamic>{};
    _enabled = rm['enabled'] == true;
    _hour = (rm['hour'] is num) ? (rm['hour'] as num).toInt() : 21;
    _minute = (rm['minute'] is num) ? (rm['minute'] as num).toInt() : 0;
    _hourCtl.text = _hour.toString().padLeft(2, '0');
    _minCtl.text = _minute.toString().padLeft(2, '0');
    final mr = widget.controller.store?.state.settings.raw['monthlyReport'];
    if (mr is Map) {
      _mrEnabled = mr['enabled'] == true;
      _mrDay = (num.tryParse('${mr['day'] ?? 1}') ?? 1).toInt().clamp(1, 28);
      _mrHour = (num.tryParse('${mr['hour'] ?? 9}') ?? 9).toInt().clamp(0, 23);
      _mrMinute =
          (num.tryParse('${mr['minute'] ?? 0}') ?? 0).toInt().clamp(0, 59);
    }
    _mrDayCtl.text = _mrDay.toString().padLeft(2, '0');
    _mrHourCtl.text = _mrHour.toString().padLeft(2, '0');
    _mrMinCtl.text = _mrMinute.toString().padLeft(2, '0');
    final spike = widget.controller.store?.state.settings.raw['spikeAlert'];
    if (spike is Map) {
      _spikeEnabled = spike['enabled'] == true;
      _spikePct =
          (num.tryParse('${spike['pct'] ?? 50}') ?? 50).toInt().clamp(10, 500);
    }
    _spikePctCtl.text = _spikePct.toString();
    _expiryEnabled =
        widget.controller.store?.state.settings.raw['benefitExpiryRemind'] !=
            false;
    _creditRepayEnabled =
        widget.controller.store?.state.settings.raw['creditRepayRemind'] !=
            false;
    _installmentEnabled =
        widget.controller.store?.state.settings.raw['installmentRemind'] !=
            false;
  }

  void _toast(String msg) => showAppToast(context, msg);

  /// 保存设置并真正排上系统通知（关掉 App 也能收到）
  Future<void> _save() async {
    final store = widget.controller.store;
    if (store == null) return;
    final h = int.tryParse(_hourCtl.text.trim()) ?? _hour;
    final m = int.tryParse(_minCtl.text.trim()) ?? _minute;
    _hour = h < 0 ? 0 : (h > 23 ? 23 : h);
    _minute = m < 0 ? 0 : (m > 59 ? 59 : m);
    final md = int.tryParse(_mrDayCtl.text.trim()) ?? _mrDay;
    final mh = int.tryParse(_mrHourCtl.text.trim()) ?? _mrHour;
    final mm = int.tryParse(_mrMinCtl.text.trim()) ?? _mrMinute;
    _mrDay = md < 1 ? 1 : (md > 28 ? 28 : md);
    _mrHour = mh < 0 ? 0 : (mh > 23 ? 23 : mh);
    _mrMinute = mm < 0 ? 0 : (mm > 59 ? 59 : mm);
    final sp = int.tryParse(_spikePctCtl.text.trim()) ?? _spikePct;
    _spikePct = sp < 10 ? 10 : (sp > 500 ? 500 : sp);

    if (_enabled || _mrEnabled || _spikeEnabled) {
      final allowed = await Notifier.requestPermission();
      if (!allowed) {
        _toast('未获得通知权限，请到系统设置里允许有数发送通知');
        return;
      }
    }
    if (_enabled) {
      await Notifier.scheduleDaily(hour: _hour, minute: _minute);
    } else {
      await Notifier.cancelDaily();
    }
    if (_mrEnabled) {
      await Notifier.scheduleMonthly(
          day: _mrDay, hour: _mrHour, minute: _mrMinute);
    } else {
      await Notifier.cancelMonthly();
    }

    store.state.settings.raw['reminder'] = {
      'enabled': _enabled,
      'hour': _hour,
      'minute': _minute
    };
    store.state.settings.raw['remind'] = _enabled;
    store.state.settings.raw['monthlyReport'] = {
      'enabled': _mrEnabled,
      'day': _mrDay,
      'hour': _mrHour,
      'minute': _mrMinute,
    };
    store.state.settings.raw['spikeAlert'] = {
      'enabled': _spikeEnabled,
      'pct': _spikePct,
    };
    // app_controller_checks 里 benefitExpiryRemind=false 才关闭，默认开启。
    store.state.settings.raw['benefitExpiryRemind'] = _expiryEnabled;
    store.state.settings.raw['creditRepayRemind'] = _creditRepayEnabled;
    store.state.settings.raw['installmentRemind'] = _installmentEnabled;
    // 重新开启时清掉去重标记，让首次打开即可检测
    if (_spikeEnabled) store.state.settings.raw.remove('lastSpikeAlertDay');
    if (_expiryEnabled)
      store.state.settings.raw.remove('lastBenefitExpiryAlertDay');
    if (_creditRepayEnabled)
      store.state.settings.raw.remove('lastCreditRepayAlertDay');
    if (_installmentEnabled)
      store.state.settings.raw.remove('lastInstallmentAlertDay');
    widget.controller.commit();
    if (!mounted) return;
    final enabledReminders = <String>[];
    if (_enabled) {
      enabledReminders.add(
          '每日 ${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')} 记账提醒');
    }
    if (_mrEnabled) {
      enabledReminders.add(
          '每月 $_mrDay 日 ${_mrHour.toString().padLeft(2, '0')}:${_mrMinute.toString().padLeft(2, '0')} 报告提醒');
    }
    if (_spikeEnabled) {
      enabledReminders.add('消费异常预警（高于历史月均 $_spikePct%）');
    }
    if (_expiryEnabled) {
      enabledReminders.add('券包到期提醒');
    }
    if (_creditRepayEnabled) {
      enabledReminders.add('信用卡还款提醒');
    }
    if (_installmentEnabled) {
      enabledReminders.add('分期每期提醒');
    }
    _toast(enabledReminders.isEmpty
        ? '已关闭所有提醒'
        : '已保存：${enabledReminders.join('；')}');
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.controller.store;
    if (store == null) return const Scaffold(body: SizedBox.shrink());
    _load();

    return IcosPage(
      title: '记账提醒',
      footer: primaryButton('保存提醒', _save),
      children: [
        card([
          optionRow(
            icon: Icons.notifications_none,
            title: '每日记账提醒',
            right: icosSwitch(_enabled, (v) => setState(() => _enabled = v)),
          ),
        ]),
        if (_enabled) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(tr('提醒时间（时 / 分）'),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
          ),
          Row(
            children: [
              Expanded(child: _numField(_hourCtl)),
              const SizedBox(width: 10),
              Expanded(child: _numField(_minCtl)),
            ],
          ),
        ],
        const SizedBox(height: 18),
        card([
          optionRow(
            icon: Icons.insights_outlined,
            title: '月度报告提醒',
            right:
                icosSwitch(_mrEnabled, (v) => setState(() => _mrEnabled = v)),
          ),
        ]),
        if (_mrEnabled) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(tr('提醒日期与时间（日 / 时 / 分）'),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
          ),
          Row(
            children: [
              Expanded(child: _numField(_mrDayCtl)),
              const SizedBox(width: 10),
              Expanded(child: _numField(_mrHourCtl)),
              const SizedBox(width: 10),
              Expanded(child: _numField(_mrMinCtl)),
            ],
          ),
        ],
        const SizedBox(height: 18),
        card([
          optionRow(
            icon: Icons.trending_up,
            title: '消费异常预警',
            sub: '某分类本月支出明显高于平时时提醒',
            right: icosSwitch(
                _spikeEnabled, (v) => setState(() => _spikeEnabled = v)),
          ),
        ]),
        if (_spikeEnabled) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(tr('超出多少算异常（%）'),
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: pal.secondary)),
          ),
          Row(
            children: [
              SizedBox(
                width: 90,
                child: _numField(_spikePctCtl),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(tr('填 50 表示某分类本月支出比历史月均高 50% 就提醒，每天最多一次。'),
                    style: TextStyle(
                        fontSize: 11, color: pal.tertiary, height: 1.4)),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        card([
          optionRow(
            icon: Icons.card_giftcard,
            title: '券包到期提醒',
            sub: '券包过期或 7 天内到期且未用完时提醒',
            right: KeyedSubtree(
              key: const Key('benefit-expiry-remind-switch'),
              child: icosSwitch(
                  _expiryEnabled, (v) => setState(() => _expiryEnabled = v)),
            ),
          ),
        ]),
        const SizedBox(height: 18),
        card([
          optionRow(
            icon: Icons.credit_card_outlined,
            title: '信用卡还款提醒',
            sub: '还款日当天或前一天提醒（需设置还款日）',
            right: icosSwitch(_creditRepayEnabled,
                (v) => setState(() => _creditRepayEnabled = v)),
          ),
          optionRow(
            icon: Icons.event_repeat_outlined,
            title: '分期每期提醒',
            sub: '分期每期到期当天或前一天提醒',
            right: icosSwitch(_installmentEnabled,
                (v) => setState(() => _installmentEnabled = v)),
          ),
        ]),
        fieldHint('关闭 App 仍能收通知；异常预警需近 3 个月至少 2 个月有该类支出。'),
      ],
    );
  }

  Widget _numField(TextEditingController ctl) => Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
            color: pal.surface, borderRadius: BorderRadius.circular(12)),
        child: TextField(
          controller: ctl,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.w600, color: pal.label),
          decoration: const InputDecoration(
              border: InputBorder.none, isDense: true, counterText: ''),
        ),
      );
}
