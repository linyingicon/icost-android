import 'package:youshu_app/core/errors/app_exception.dart';
import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/data/datasources/store.dart';
import 'package:youshu_app/data/repositories/repository.dart';

/// 设置 / 安全 / 同步配置的数据访问抽象（P1-02）。
class SettingsRepository extends Repository {
  SettingsRepository(super.storeProvider)
      : super(errorCode: AppErrorCode.database);

  AppSettings get settings =>
      guard('settings.read', () => store.state.settings);

  String baseCurrency() =>
      guard('settings.baseCurrency', () => store.baseCurrency());

  /// 锁屏 / 生物识别等安全快照（用于恢复备份时保留本机安全设置）。
  Map<String, dynamic> securitySnapshot() =>
      guard('settings.securitySnapshot', () => store.securitySnapshot());

  void applySecurity(Map<String, dynamic> snapshot) =>
      guard('settings.applySecurity', () => store.applySecurity(snapshot));

  void setWebDav(Map<String, dynamic> patch) =>
      guard('settings.setWebDav', () => store.setWebDav(patch));

  Map<String, dynamic> webdavMap() =>
      guard('settings.webdavMap', () => store.webdavMap());

  void setCloudBase(Map<String, dynamic> patch) =>
      guard('settings.setCloudBase', () => store.setCloudBase(patch));

  Map<String, dynamic> cloudbaseMap() =>
      guard('settings.cloudbaseMap', () => store.cloudbaseMap());

  void setWechatId(String value) =>
      guard('settings.setWechatId', () => store.setWechatId(value));

  String wechatId() => guard('settings.wechatId', () => store.wechatId());

  void setProfileName(String value) =>
      guard('settings.setProfileName', () => store.setProfileName(value));

  void setRate(String code, num value) =>
      guard('settings.setRate', () => store.setRate(code, value));

  int applyOnlineRates(Map<String, double> rates, {String source = 'online'}) =>
      guard('settings.applyOnlineRates',
          () => store.applyOnlineRates(rates, source: source));

  bool applyRemoteConfig(dynamic config, {bool force = false}) => guard(
        'settings.applyRemoteConfig',
        () => store.applyRemoteConfig(config, force: force),
      );

  String cloudbaseDeviceId() =>
      guard('settings.cloudbaseDeviceId', () => store.cloudbaseDeviceId());
}
