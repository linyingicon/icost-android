import 'package:youshu_app/core/storage/storage_manager.dart';
import 'package:youshu_app/core/database/database_connection_default.dart'
    if (dart.library.io) 'package:youshu_app/core/database/database_manager.dart'
    if (dart.library.js_interop) 'package:youshu_app/core/database/database_connection_web.dart'
    as backend;

StatePersistence createStateStore(String databasePath, String legacyPath,
        {String? keyPath}) =>
    backend.createStateStore(databasePath, legacyPath, keyPath: keyPath);
