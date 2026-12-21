import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/storage/json_storage_default.dart';

StatePersistence createStateStore(String databasePath, String legacyPath,
        {String? keyPath}) =>
    createJsonStore(legacyPath, keyPath: keyPath);
