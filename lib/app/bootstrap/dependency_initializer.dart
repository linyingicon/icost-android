/// 依赖容器初始化入口（隔离 AppController 与具体装配实现，P1-07）。
library;

import '../../core/storage/storage_manager.dart';
import '../../data/datasources/store.dart';
import '../../data/models/models.dart';
import '../di/dependency_container.dart';

/// 创建并装配全部 Repository / Controller。
AppDependencies initializeAppDependencies({
  required Store Function() storeProvider,
  required StatePersistence? Function() persistenceProvider,
  required IcostState? Function() stateOf,
  required Store? Function() storeOf,
  required void Function() commit,
  required void Function() notify,
  required bool Function() readOnlyOf,
  required void Function(IcostState next, {bool keepSecurity}) replaceStateOf,
  required void Function(IcostState state) saveNow,
}) {
  return AppDependencies.create(
    storeProvider: storeProvider,
    persistenceProvider: persistenceProvider,
    stateOf: stateOf,
    storeOf: storeOf,
    commit: commit,
    notify: notify,
    readOnlyOf: readOnlyOf,
    replaceStateOf: replaceStateOf,
    saveNow: saveNow,
  );
}
