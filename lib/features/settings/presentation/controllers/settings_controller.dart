import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/core/di/controller_host.dart';

/// 设置 / 安全 / 同步配置控制器（P1-01）。
class SettingsController {
  SettingsController(this._host);

  final ControllerHost _host;

  SettingsRepository get _repo => _host.repositories.settings;

  AppSettings get settings => _repo.settings;

  String get baseCurrency => _repo.baseCurrency();

  Map<String, dynamic> securitySnapshot() => _repo.securitySnapshot();

  void applySecurity(Map<String, dynamic> snapshot) {
    _repo.applySecurity(snapshot);
    _host.commit();
  }

  void setWebDav(Map<String, dynamic> patch) {
    _repo.setWebDav(patch);
    _host.commit();
  }

  void setCloudBase(Map<String, dynamic> patch) {
    _repo.setCloudBase(patch);
    _host.commit();
  }

  void setWechatId(String value) {
    _repo.setWechatId(value);
    _host.commit();
  }

  void setProfileName(String value) {
    _repo.setProfileName(value);
    _host.commit();
  }

  void setRate(String code, num value) {
    _repo.setRate(code, value);
    _host.commit();
  }

  int applyOnlineRates(Map<String, double> rates, {String source = 'online'}) {
    final n = _repo.applyOnlineRates(rates, source: source);
    _host.commit();
    return n;
  }

  bool applyRemoteConfig(dynamic config, {bool force = false}) {
    final changed = _repo.applyRemoteConfig(config, force: force);
    if (changed) _host.commit();
    return changed;
  }
}
