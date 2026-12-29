import 'package:bluebubbles/database/migration/storage_migration_adapter.dart';

/// ObjectBox is native-only; returns `null` on Web so no ObjectBox/FFI code is pulled in.
StorageMigrationBackend? createObjectBoxMigrationBackend() => null;
