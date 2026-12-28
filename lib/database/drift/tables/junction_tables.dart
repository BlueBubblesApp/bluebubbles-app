import 'package:drift/drift.dart';

import 'contacts_v2_table.dart';
import 'custom_groups_table.dart';
import 'handles_table.dart';

/// Join table linking chats to their ordered participant handles (`chat_handles`).
@DataClassName('ChatHandleRow')
class ChatHandlesTable extends Table {
  @override
  String get tableName => 'chat_handles';

  IntColumn get chatId => integer().customConstraint('NOT NULL REFERENCES chats(id) ON DELETE CASCADE')();
  IntColumn get handleId => integer().references(HandlesTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {chatId, handleId};
}

/// Join table linking contacts to handles (`contact_handles`).
@DataClassName('ContactHandleRow')
class ContactHandlesTable extends Table {
  @override
  String get tableName => 'contact_handles';

  IntColumn get contactId => integer().references(ContactsV2Table, #id, onDelete: KeyAction.cascade)();
  IntColumn get handleId => integer().references(HandlesTable, #id, onDelete: KeyAction.cascade)();

  @override
  Set<Column> get primaryKey => {contactId, handleId};
}

/// Join table linking custom groups to chats (`custom_group_chats`).
@DataClassName('CustomGroupChatRow')
class CustomGroupChatsTable extends Table {
  @override
  String get tableName => 'custom_group_chats';

  IntColumn get groupId => integer().references(CustomGroupsTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get chatId => integer().customConstraint('NOT NULL REFERENCES chats(id) ON DELETE CASCADE')();

  @override
  Set<Column> get primaryKey => {groupId, chatId};
}

/// Secondary indexes for people and junction tables.
const List<String> createPeopleAndJunctionIndexesSql = [
  'CREATE INDEX IF NOT EXISTS idx_handles_address ON handles(address)',
  'CREATE INDEX IF NOT EXISTS idx_handles_original_rowid ON handles(original_rowid)',
  'CREATE INDEX IF NOT EXISTS idx_chat_handles_handle ON chat_handles(handle_id)',
  'CREATE INDEX IF NOT EXISTS idx_chat_handles_chat_order ON chat_handles(chat_id, sort_order)',
  'CREATE INDEX IF NOT EXISTS idx_contact_handles_handle ON contact_handles(handle_id)',
  'CREATE INDEX IF NOT EXISTS idx_custom_group_chats_chat ON custom_group_chats(chat_id)',
];
