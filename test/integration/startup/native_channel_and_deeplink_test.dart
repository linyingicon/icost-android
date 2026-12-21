import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 防止「Dart 与 Android 原生通道名不匹配」这类静默失效再次发生。
/// 这类 bug 编译期无感，但 APK 上应用内更新 / 图片分享会 100% 失败。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const dartSrc = 'lib/core/utils/app_install.dart';
  const shareSrc = 'lib/features/analytics/data/report_share_io.dart';
  const ktSrc =
      'android/app/src/main/kotlin/com/icost/icost_flutter/MainActivity.kt';
  const mainSrc = 'lib/app/router/app_router.dart';
  const routeNamesSrc = 'lib/app/router/route_names.dart';

  test('P0：应用内更新通道名 Dart 与 Kotlin 一致', () {
    final dart = File(dartSrc).readAsStringSync();
    final kt = File(ktSrc).readAsStringSync();
    expect(dart, contains("com.youshu.app/app_update"));
    expect(kt, contains('"com.youshu.app/app_update"'));
    expect(kt, isNot(contains('"com.icost.icost_flutter/app_update"')));
  });

  test('P0：图片分享通道名 Dart 与 Kotlin 一致', () {
    final dart = File(shareSrc).readAsStringSync();
    final kt = File(ktSrc).readAsStringSync();
    expect(dart, contains("com.youshu.app/share"));
    expect(kt, contains('"com.youshu.app/share"'));
    expect(kt, isNot(contains('"com.icost.icost_flutter/share"')));
  });

  test('深链：asset-allocation 直达财务健康页，tracking 各类型落到对应 kind', () {
    final main = File(mainSrc).readAsStringSync();
    final names = File(routeNamesSrc).readAsStringSync();
    expect(names, contains("assetAllocation = 'asset-allocation'"));
    expect(main, contains('case RouteNames.assetAllocation:'));
    expect(main, contains('FinancialHealthPage('));
    expect(main, contains('computeHealth(store)'));
    expect(main, contains("TrackingPage(controller: controller, kind: 'all')"));
    expect(
        main, contains("TrackingPage(controller: controller, kind: 'refund')"));
    expect(
        main, contains("TrackingPage(controller: controller, kind: 'claim')"));
    expect(main,
        contains("TrackingPage(controller: controller, kind: 'transfer')"));
    expect(main, contains("TrackingPage(controller: controller, kind: 'rc')"));
  });

  test('孤儿页 RemoteConfigPage 已清理，无残留引用', () {
    expect(
        Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .any((f) => f.path.endsWith('remote_config_page.dart')),
        isFalse);
    final main = File(mainSrc).readAsStringSync();
    expect(main, isNot(contains('RemoteConfigPage')));
  });
}
