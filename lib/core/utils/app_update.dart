/// 在线更新：移动端走完整下载 + 增量补丁 + 原生安装器；
/// Web 端只保留「检查更新」能力（网页本身无需安装包）。
export 'package:youshu_app/data/models/app_update_models.dart';
export 'package:youshu_app/data/datasources/app_update_client_web.dart'
    if (dart.library.io) 'package:youshu_app/data/datasources/app_update_client_io.dart';
