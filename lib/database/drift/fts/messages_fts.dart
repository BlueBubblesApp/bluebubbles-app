/// Pure SQL definitions for messaging indexes, FTS5 full-text search virtual table,
/// synchronization triggers, and safe FTS5 query sanitization.
library;

/// Composite and partial indexes for `messages`, `chats`, and `attachments`.
const List<String> createMessagingIndexesSql = [
  'CREATE INDEX IF NOT EXISTS idx_messages_chat_timeline '
      'ON messages (chat_id, date_deleted, date_created DESC)',
  'CREATE INDEX IF NOT EXISTS idx_messages_associated_guid '
      'ON messages (associated_message_guid)',
  'CREATE INDEX IF NOT EXISTS idx_messages_thread_originator '
      'ON messages (thread_originator_guid)',
  'CREATE INDEX IF NOT EXISTS idx_messages_bookmarked '
      'ON messages (chat_id, is_bookmarked) WHERE is_bookmarked = 1',
  'CREATE INDEX IF NOT EXISTS idx_messages_original_rowid '
      'ON messages (original_rowid)',
  'CREATE INDEX IF NOT EXISTS idx_messages_handle_fk '
      'ON messages (handle_fk)',
  'CREATE INDEX IF NOT EXISTS idx_messages_handle_id '
      'ON messages (handle_id)',
  'CREATE INDEX IF NOT EXISTS idx_messages_date_created '
      'ON messages (date_created DESC)',
  'CREATE INDEX IF NOT EXISTS idx_messages_schedule_type '
      'ON messages (schedule_type) WHERE schedule_type IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS idx_chats_active_order '
      'ON chats (date_deleted, is_pinned DESC, pin_index ASC, latest_message_date DESC)',
  'CREATE INDEX IF NOT EXISTS idx_chats_latest_message_id '
      'ON chats (latest_message_id)',
  'CREATE INDEX IF NOT EXISTS idx_chats_identifier '
      'ON chats (chat_identifier)',
  'CREATE INDEX IF NOT EXISTS idx_attachments_message '
      'ON attachments (message_id)',
  'CREATE INDEX IF NOT EXISTS idx_attachments_mime '
      'ON attachments (mime_type) WHERE mime_type IS NOT NULL',
];

/// External-content FTS5 virtual table indexing `messages(text, subject)`.
const String createMessagesFtsTableSql =
    'CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5('
    "text, subject, content='messages', content_rowid='id', tokenize='unicode61')";

/// Triggers keeping `messages_fts` synchronized with `messages` mutations.
const List<String> createMessagesFtsTriggersSql = [
  'CREATE TRIGGER IF NOT EXISTS messages_fts_ai AFTER INSERT ON messages BEGIN '
      'INSERT INTO messages_fts(rowid, text, subject) '
      'VALUES (new.id, new.text, new.subject); '
      'END',
  'CREATE TRIGGER IF NOT EXISTS messages_fts_ad AFTER DELETE ON messages BEGIN '
      "INSERT INTO messages_fts(messages_fts, rowid, text, subject) "
      "VALUES ('delete', old.id, old.text, old.subject); "
      'END',
  'CREATE TRIGGER IF NOT EXISTS messages_fts_au AFTER UPDATE OF text, subject ON messages BEGIN '
      "INSERT INTO messages_fts(messages_fts, rowid, text, subject) "
      "VALUES ('delete', old.id, old.text, old.subject); "
      'INSERT INTO messages_fts(rowid, text, subject) '
      'VALUES (new.id, new.text, new.subject); '
      'END',
];

/// Statements creating the `messages_fts` virtual table and all sync triggers.
const List<String> createMessagesFtsSql = [createMessagesFtsTableSql, ...createMessagesFtsTriggersSql];

/// Statements dropping the `messages_fts` sync triggers (e.g. before bulk imports).
const List<String> dropMessagesFtsTriggersSql = [
  'DROP TRIGGER IF EXISTS messages_fts_ai',
  'DROP TRIGGER IF EXISTS messages_fts_ad',
  'DROP TRIGGER IF EXISTS messages_fts_au',
];

/// Rebuilds the `messages_fts` inverted index from the `messages` content table.
const String rebuildMessagesFtsSql = "INSERT INTO messages_fts(messages_fts) VALUES('rebuild')";

/// Instant O(1) wipe of the `messages_fts` inverted index (used by `AppDatabase.resetAll` / `resetMessagingData`).
const String deleteAllMessagesFtsSql = "INSERT INTO messages_fts(messages_fts) VALUES('delete-all')";

/// SQL `IN (...)` literal list matching `Message.isReaction` / `ReactionTypes.associatedTypes`.
const String reactionAssociatedTypesSqlList =
    "'love', 'like', 'dislike', 'laugh', 'emphasize', 'question', "
    "'-love', '-like', '-dislike', '-laugh', '-emphasize', '-question', "
    "'2000', '2001', '2002', '2003', '2004', '2005', '2006', '2007', "
    "'3000', '3001', '3002', '3003', '3004', '3005', '3006', '3007', "
    "'sticker', '1000', '4000', '4001'";

/// Escapes SQL `LIKE` wildcards (`%`, `_`, and `\`) for use with `ESCAPE '\'`.
String escapeSqlLike(String input) => input.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

final RegExp _whitespacePattern = RegExp(r'\s+');
final RegExp _ftsWordCharPattern = RegExp(r'[\p{L}\p{N}_]', unicode: true);

/// Splits raw user search text into sanitized whitespace-separated tokens.
List<String> tokenizeSearchQuery(String raw) {
  final cleaned = raw.replaceAll('"', ' ').replaceAll('\u0000', ' ').trim();
  if (cleaned.isEmpty) return const [];
  return cleaned.split(_whitespacePattern).where((token) => token.isNotEmpty).toList();
}

/// Converts raw user search text into a safe FTS5 prefix-match query string.
///
/// Each whitespace-separated token is stripped of double quotes and NUL bytes,
/// wrapped in double quotes, and suffixed with `*` (e.g. `hello world` ->
/// `"hello"* "world"*`). Wrapping tokens in double quotes neutralizes FTS5
/// boolean keywords (`AND`, `OR`, `NOT`, `NEAR`), column filters (`:`), and
/// punctuation so arbitrary user input never triggers an FTS5 syntax error.
///
/// Returns an empty string when [raw] contains no FTS5-indexable tokens (e.g.
/// whitespace or punctuation-only queries like `???`), allowing callers to fall
/// back cleanly to a parameterized `LIKE` search.
String sanitizeFts5Query(String raw) {
  final tokens = tokenizeSearchQuery(raw);
  if (tokens.isEmpty) return '';

  // If any token has no unicode61 word characters (punctuation/symbol only),
  // FTS5 cannot match it; signal caller to use the LIKE fallback directly.
  if (tokens.any((token) => !_ftsWordCharPattern.hasMatch(token))) {
    return '';
  }

  return tokens.map((token) => '"$token"*').join(' ');
}
