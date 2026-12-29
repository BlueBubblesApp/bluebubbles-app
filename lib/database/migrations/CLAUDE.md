# database/migrations/ — Database Schema Migrations

Legacy ObjectBox migrations (`message_handle_relationship_migration.dart` and `chat_latest_message_migration.dart`) were removed during the Drift database cutover.

Drift schema migrations are managed through `AppDatabase.migration` (`MigrationStrategy`) in `lib/database/drift/app_database.dart`.

## Related
- Drift database & schema: `lib/database/drift/app_database.dart`
- Database facade: `lib/database/database.dart`
