import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Ids that exist only on this phone until the server confirms the create.
const kLocalIdPrefix = 'local-';
bool isLocalId(String? id) => id != null && id.startsWith(kLocalIdPrefix);

/// One change made on this phone that the server doesn't know about yet.
///
/// Types: task.create · task.update · task.complete · task.reopen · task.snooze · task.delete ·
/// goal.create · goal.update · goal.delete · note.create · note.update · note.delete. [ref] is the task/goal/note the
/// change is about (a local id while the create is still queued); [body] carries the payload. Once a create has been
/// *sent* ([sent]) without us seeing the answer, the next attempt first looks the item up on the server instead of
/// blindly creating it again (notes carry a `clientId` instead: the server answers a repeated create with the note
/// it already made, and edits merged into a queued note change are re-sent if the answer lacks them).
class OutboxOp {
  OutboxOp({
    required this.key,
    required this.type,
    required this.ref,
    Map<String, dynamic>? body,
    this.sent = false,
    this.attempts = 0,
    this.refresh = false,
  }) : body = body ?? {};

  final String key; // client-generated, unique
  final String type;
  String ref;
  final Map<String, dynamic> body;
  bool sent;
  int attempts;

  /// Pull the whole list from the server after this one succeeds (creates, repeats, goal links…).
  bool refresh;

  bool get isCreate =>
      type == 'task.create' || type == 'goal.create' || type == 'note.create';

  Map<String, dynamic> toJson() => {
    'key': key,
    'type': type,
    'ref': ref,
    'body': body,
    'sent': sent,
    'attempts': attempts,
    'refresh': refresh,
  };

  factory OutboxOp.fromJson(Map<String, dynamic> j) => OutboxOp(
    key: j['key'] as String,
    type: j['type'] as String,
    ref: j['ref'] as String,
    body: Map<String, dynamic>.from(j['body'] as Map? ?? {}),
    sent: j['sent'] == true,
    attempts: (j['attempts'] as num?)?.toInt() ?? 0,
    refresh: j['refresh'] == true,
  );
}

/// Everything kept on the phone for one account.
class OfflineSnapshot {
  OfflineSnapshot({
    this.tasks = const [],
    this.goals = const [],
    this.notes = const [],
    this.outbox = const [],
  });
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> goals;
  final List<Map<String, dynamic>> notes;
  final List<OutboxOp> outbox;
}

/// Per-account cache + outbox in SharedPreferences. The key contains the account id, so one account's data is
/// never read, shown or sent as another's.
class OfflineStore {
  OfflineStore(this._p);
  final SharedPreferences _p;

  /// Write-through copy of what this process saved. `SharedPreferences.reload()` (used by the snooze code) can briefly
  /// drop a value that is still being written from the plugin's in-memory cache; the mirror never forgets it.
  final Map<String, String?> _mem = {};
  SharedPreferences get prefs => _p;

  static const _prefix = 'offline.v1.';
  static String keyFor(String userId) => '$_prefix$userId';

  OfflineSnapshot? load(String userId) {
    final k = keyFor(userId);
    final raw = _mem.containsKey(k) ? _mem[k] : _p.getString(k);
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      List<Map<String, dynamic>> maps(Object? v) => [
        for (final e in (v as List? ?? const []))
          Map<String, dynamic>.from(e as Map),
      ];
      return OfflineSnapshot(
        tasks: maps(m['tasks']),
        goals: maps(m['goals']),
        notes: maps(m['notes']),
        outbox: [for (final o in maps(m['outbox'])) OutboxOp.fromJson(o)],
      );
    } catch (_) {
      return null; // unreadable: treat as no cache (the server is the source of truth)
    }
  }

  Future<void> save(String userId, OfflineSnapshot s) {
    final k = keyFor(userId);
    final text = jsonEncode({
      'tasks': s.tasks,
      'goals': s.goals,
      'notes': s.notes,
      'outbox': [for (final o in s.outbox) o.toJson()],
    });
    _mem[k] = text;
    return _p.setString(k, text);
  }

  Future<void> remove(String userId) {
    final k = keyFor(userId);
    _mem[k] = null;
    return _p.remove(k);
  }
}
