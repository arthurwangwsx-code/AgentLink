import 'package:sqlite3/sqlite3.dart';

import '../domain/chat_models.dart';
import '../runtime/recall.dart';

/// A disposable relational view of ArchiveStore. Never persist another plaintext
/// transcript or an FTS shadow file. The archive is authoritative on every launch.
class HistoryIndex {
  Database? _db;
  bool _fts = false;
  bool get supportsTrigrams => _fts;
  final _versions = <String, int>{};

  Database _open() {
    final db = sqlite3.openInMemory();
    db.execute('''
      PRAGMA temp_store=MEMORY;
      CREATE TABLE chats(id TEXT PRIMARY KEY, host TEXT, agent TEXT, protocol TEXT,
        remote_id TEXT, archived INTEGER NOT NULL, updated INTEGER NOT NULL);
      CREATE INDEX by_source ON chats(host,agent,protocol,remote_id);
      CREATE INDEX by_date ON chats(archived,updated DESC);
      CREATE TABLE messages(chat TEXT NOT NULL, ordinal INTEGER NOT NULL, role TEXT NOT NULL,
        turn_id TEXT, sent INTEGER NOT NULL, body TEXT NOT NULL, UNIQUE(chat,ordinal));
    ''');
    try {
      db.execute('''CREATE VIRTUAL TABLE terms USING fts5(body, content='messages',content_rowid='rowid',tokenize='trigram');
        CREATE TRIGGER add_term AFTER INSERT ON messages BEGIN
          INSERT INTO terms(rowid,body) VALUES(new.rowid,new.body);
        END;
        CREATE TRIGGER drop_term BEFORE DELETE ON messages BEGIN
          INSERT INTO terms(terms,rowid,body) VALUES('delete',old.rowid,old.body);
        END;''');
      _fts = true;
    } on SqliteException {
      // Some platform SQLite builds omit FTS5. Literal substring search still works.
      _fts = false;
    }
    return db;
  }

  static String metadata(ConversationRecord c) => [
    c.title,
    c.modelId,
    c.agentTitle,
    c.hostLabel,
    c.hostKey,
    c.cwd,
  ].whereType<String>().join(' ');
  static int _version(ConversationRecord c) => Object.hash(
    metadata(c),
    c.isArchived,
    c.updatedAtMs,
    c.remoteSessionId,
    c.assistantId,
    c.protocol,
    Object.hashAll(
      c.entries.map(
        (m) => Object.hash(
          m.body,
          m.timestampMs,
          m.remoteTurnId,
          m.isUser,
          Object.hashAll(m.attachments.map((a) => a.name)),
          Object.hashAll(m.toolCalls.map((s) => s.summary)),
        ),
      ),
    ),
  );

  void _sync(Database db, Iterable<ConversationRecord> source) {
    final versions = {for (final c in source) c.id: _version(c)};
    final changed = versions.keys
        .where((id) => versions[id] != _versions[id])
        .toSet();
    final removed = _versions.keys
        .where((id) => !versions.containsKey(id))
        .toSet();
    if (changed.isEmpty && removed.isEmpty) return;
    db.execute('BEGIN');
    try {
      for (final id in {...changed, ...removed}) {
        db.execute('DELETE FROM messages WHERE chat=?', [id]);
        db.execute('DELETE FROM chats WHERE id=?', [id]);
      }
      final add = db.prepare('INSERT INTO messages VALUES(?,?,?,?,?,?)');
      try {
        for (final c in source) {
          if (!changed.contains(c.id)) continue;
          db.execute('INSERT INTO chats VALUES(?,?,?,?,?,?,?)', [
            c.id,
            c.hostKey,
            c.assistantId ?? c.agentTitle,
            c.protocol.name,
            c.remoteSessionId,
            c.isArchived ? 1 : 0,
            c.updatedAtMs,
          ]);
          add.execute([
            c.id,
            -1,
            'header',
            null,
            c.updatedAtMs,
            metadata(c).toLowerCase(),
          ]);
          for (final (i, m) in c.entries.indexed) {
            add.execute([
              c.id,
              i,
              m.isUser ? 'user' : 'assistant',
              m.remoteTurnId,
              m.timestampMs,
              Recall.messageText(m).toLowerCase(),
            ]);
          }
        }
      } finally {
        add.close();
      }
      db.execute('COMMIT');
      _versions
        ..clear()
        ..addAll(versions);
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  Set<String> match(
    Iterable<ConversationRecord> source,
    String text, {
    String? host,
    String? agent,
    int? since,
    bool archived = true,
  }) {
    final db = _db ??= _open();
    _sync(db, source);
    final q = text.trim().toLowerCase();
    final trigram =
        _fts && q.runes.length >= 3 && !q.contains('\x00') && q.length < 512;
    final where = [
      if (!archived) 'c.archived=0',
      if (host != null) 'c.host=?',
      if (agent != null) 'c.agent=?',
      if (since != null) 'c.updated>=?',
      if (trigram) 'm.rowid IN (SELECT rowid FROM terms WHERE terms MATCH ?)',
      'instr(m.body,?)>0',
    ];
    final rows = db.select(
      'SELECT DISTINCT c.id FROM chats c JOIN messages m ON m.chat=c.id WHERE ${where.join(" AND ")}',
      [?host, ?agent, ?since, if (trigram) '"${q.replaceAll('"', '""')}"', q],
    );
    return rows.map((r) => r['id'] as String).toSet();
  }

  void close() {
    _db?.close();
    _db = null;
    _versions.clear();
    _fts = false;
  }
}
