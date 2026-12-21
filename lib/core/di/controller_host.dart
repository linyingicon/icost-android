/// 控制器共享运行时（P1-01 / P1-07）。
///
/// 各领域 Controller 通过 [ControllerHost] 访问应用状态与统一出口，
/// 不直接依赖 AppController 的内部字段，避免控制器之间互相直接改内部状态：
/// - 读：`state` / `store` / `repositories`
/// - 写：调用 Repository 后通过 `commit()` 统一落盘 + 通知界面
/// - 替换：`replaceState` 仅由备份恢复 / 导入等受控用例调用
library;

import 'package:youshu_app/data/models/models.dart';
import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/data/repositories/repositories.dart';
import 'package:youshu_app/data/datasources/store.dart';

/// 领域控制器与 AppController 之间的受控接口（由 AppController 装配实现）。
class ControllerHost {
  ControllerHost({
    required this.stateOf,
    required this.storeOf,
    required this.repositoriesOf,
    required this.commit,
    required this.notify,
    required this.readOnlyOf,
    required this.replaceStateOf,
    required this.saveNow,
    required this.persistenceOf,
    required this.exportJsonAsync,
  });

  final IcostState? Function() stateOf;
  final Store? Function() storeOf;
  final AppRepositories Function() repositoriesOf;

  /// 写操作完成后的统一提交：通知界面 + 合并落盘。
  final void Function() commit;

  /// 仅刷新界面（不落盘）。
  final void Function() notify;

  final bool Function() readOnlyOf;

  /// 整体替换状态（导入 / 恢复 / 重置），保留本机安全与同步登录态。
  final void Function(IcostState next, {bool keepSecurity}) replaceStateOf;

  /// 立即落盘一份状态（受只读保护约束）。
  final void Function(IcostState state) saveNow;

  final StatePersistence? Function() persistenceOf;

  /// 导出整包 JSON（编码在后台 isolate）。
  final Future<String> Function() exportJsonAsync;

  IcostState? get state => stateOf();
  Store? get store => storeOf();
  AppRepositories get repositories => repositoriesOf();
  bool get readOnly => readOnlyOf();
  StatePersistence? get persistence => persistenceOf();

  void replaceState(IcostState next, {bool keepSecurity = false}) =>
      replaceStateOf(next, keepSecurity: keepSecurity);
}
