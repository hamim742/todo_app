import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// In-memory fake of the backend so real flows can run in tests.
class FakeServer {
  final tasks = <Map<String, dynamic>>[];
  final goals = <Map<String, dynamic>>[];
  final expenses = <Map<String, dynamic>>[];
  final ledger = <Map<String, dynamic>>[];
  final notes = <Map<String, dynamic>>[];
  bool failGoalPatch = false; // PATCH /goals/:id is refused (400): the server says no, it is not an outage
  final requests = <String>[]; // "METHOD /path"
  final bodies =
      <String, Map<String, dynamic>>{}; // last JSON body per "METHOD /path"
  Map<String, dynamic> user = {
    'id': 'u1',
    'name': 'Guest',
    'email': 'g@guest.local',
  };
  bool rejectAccountTokens = false; // simulate an expired account token
  bool failDelete = false; // DELETE /user/me answers 500
  /// Simulates a backend with no Firebase credentials: POST /auth/google answers 503.
  bool googleUnavailable = false;
  bool failMe = false; // GET /user/me answers 500
  bool failPlanning =
      false; // PATCH /user/me with `planning` answers 500 (offline-ish)
  /// The server refuses /auth/change-password the way it does for a Google-only account.
  bool googleOnlyPassword = false;
  bool failSnooze = false; // POST /tasks/:id/snooze is refused (400)
  Completer<void>? snoozeGate; // hold the snooze response until completed (to observe the in-flight state)

  static const accountEmail = 'me@example.com';

  /// No connection at all: every request fails the way a dead network does.
  bool offline = false;

  /// The server is up but broken: every task/goal request answers 500.
  bool serverDown = false;

  /// "METHOD /path" keys whose request is processed by the server but whose response never arrives
  /// (the phone loses signal right after sending). Each key is used once.
  final loseResponse = <String>{};
  var _seq = 0;

  http.Response _ok(Object? d, [int code = 200]) => http.Response(
    jsonEncode({'success': true, 'data': d}),
    code,
    headers: {'content-type': 'application/json'},
  );
  http.Response _err(int code, String msg) => http.Response(
    jsonEncode({'success': false, 'message': msg, 'errorDetails': []}),
    code,
    headers: {'content-type': 'application/json'},
  );

  /// When true, the server leaves `provider` out (what an older backend did), so tests can cover the legacy fallback.
  bool omitProvider = false;

  /// An account that has BOTH a password and Google linked: the server says provider 'password' + hasGoogle true.
  bool dualAccount = false;

  /// When set, e-mail accounts carry `isVerified` (what the current backend sends); null leaves it out.
  bool? accountVerified;
  bool failForgot = false; // POST /auth/forgot-password answers 500

  /// The e-mailed 6-digit code every code step accepts.
  static const otp = '123456';
  static const signupTicket = 'signup-ticket';
  int resendAfterSeconds = 60;
  String? resetTicket, resetEmail; // issued by verify-reset-otp
  bool resetTicketExpired =
      false; // reset-password answers 400 'session expired'
  Map<String, dynamic>? pendingSignup; // {name,email} waiting for its code

  Map<String, dynamic> _info(String email) => {
    'email': email,
    'expiresInSeconds': 600,
    'resendAfterSeconds': resendAfterSeconds,
  };

  Map<String, dynamic> _account(
    String name,
    String email, {
    String provider = 'password',
    String? picture,
    bool hasGoogle = false,
  }) => {
    'id': 'u1',
    'name': name,
    'email': email,
    if (!omitProvider) 'provider': provider,
    if (!omitProvider) 'hasGoogle': hasGoogle,
    'picture': ?picture,
    if (accountVerified != null && provider == 'password')
      'isVerified': accountVerified,
  };

  http.Client client() => MockClient((req) async {
    if (offline) throw http.ClientException('offline');
    final path = req.url.path.replaceFirst('/api/v1', '');
    final res = await _handle(req);
    if (loseResponse.remove('${req.method} $path')) {
      throw http.ClientException('connection lost');
    }
    return res;
  });

  Future<http.Response> _handle(http.Request req) async {
    final path = req.url.path.replaceFirst('/api/v1', '');
    requests.add('${req.method} $path');
    Map<String, dynamic> body = {};
    if (req.body.isNotEmpty) {
      body = jsonDecode(req.body) as Map<String, dynamic>;
      bodies['${req.method} $path'] = body;
    }
    final auth = req.headers['Authorization'];

    if (path == '/auth/guest') {
      if (user['email'] != null &&
          !(user['email'] as String).endsWith('@guest.local')) {
        tasks.clear(); // the old guest was merged/upgraded away: a brand-new empty one is created
      }
      user = {
        'id': 'g${requests.length}',
        'name': 'Guest',
        'email': 'g@guest.local',
        if (!omitProvider) 'provider': 'guest',
      };
      return _ok({'accessToken': 'guest-token', 'user': user});
    }
    if (rejectAccountTokens && auth == 'Bearer account-token') {
      return _err(401, 'Invalid or expired token');
    }

    if (path == '/auth/upgrade' || path == '/auth/register') {
      if (body['email'] == 'taken@example.com') {
        return _err(
          409,
          'An account with this email already exists. Sign in instead.',
        );
      }
      pendingSignup = {'name': body['name'], 'email': body['email']};
      return _ok({
        ..._info(body['email'] as String),
        'signupToken': signupTicket,
      });
    }
    if (path == '/auth/resend-signup-otp') {
      if (body['signupToken'] != signupTicket) {
        return _err(400, 'This sign-up has expired. Please start again.');
      }
      return _ok(_info(body['email'] as String));
    }
    if (path == '/auth/verify-signup') {
      if (body['signupToken'] != signupTicket) {
        return _err(400, 'This sign-up has expired. Please start again.');
      }
      if (body['otp'] != otp || pendingSignup == null) {
        return _err(400, 'Incorrect code. 4 tries left.');
      }
      user = _account(
        pendingSignup!['name'] as String,
        pendingSignup!['email'] as String,
      )..['isVerified'] = true;
      pendingSignup = null;
      return _ok({'accessToken': 'account-token', 'user': user, 'merged': 0});
    }
    if (path == '/auth/verify-reset-otp') {
      if (body['otp'] != otp) return _err(400, 'Incorrect code. 4 tries left.');
      resetEmail = body['email'] as String;
      resetTicket = 'reset-ticket';
      return _ok({'resetToken': resetTicket, 'expiresInSeconds': 900});
    }
    if (path == '/auth/reset-password') {
      if (resetTicketExpired ||
          resetTicket == null ||
          body['resetToken'] != resetTicket) {
        return _err(400, 'This reset session has expired. Please start again.');
      }
      resetTicket = null;
      user = _account('Hamim', resetEmail!)..['isVerified'] = true;
      return _ok({'accessToken': 'account-token', 'user': user});
    }
    if (path == '/auth/login') {
      if (body['email'] != accountEmail || body['password'] != 'secret12') {
        return _err(401, 'Invalid credentials');
      }
      final merged = body['guestToken'] != null ? tasks.length : 0;
      user = dualAccount
          ? _account(
              'Hamim',
              accountEmail,
              picture: 'https://example.com/pic.png',
              hasGoogle: true,
            )
          : _account('Hamim', accountEmail);
      return _ok({
        'accessToken': 'account-token',
        'user': user,
        'merged': merged,
      });
    }
    if (path == '/auth/google') {
      if (googleUnavailable) {
        return _err(503, 'Google sign-in is not configured on the server');
      }
      final merged = body['guestToken'] != null ? tasks.length : 0;
      user = dualAccount
          ? _account(
              'Hamim',
              accountEmail,
              picture: 'https://example.com/pic.png',
              hasGoogle: true,
            )
          : _account(
              'Google Person',
              'g.person@gmail.com',
              provider: 'google',
              picture: 'https://example.com/pic.png',
              hasGoogle: true,
            );
      return _ok({
        'accessToken': 'account-token',
        'user': user,
        'merged': merged,
      });
    }
    if (path == '/auth/forgot-password') {
      if (failForgot) return _err(500, 'Could not send the email');
      if (body['email'] != accountEmail) {
        return _err(404, 'No account found with this email.');
      }
      return _ok(_info(body['email'] as String));
    }
    if (path == '/auth/send-verification') {
      if (user['isVerified'] == true) return _ok({'sent': false});
      return _ok({'sent': true, ..._info(user['email'] as String)});
    }
    if (path == '/auth/verify-email') {
      if (body['otp'] != otp) return _err(400, 'Incorrect code. 4 tries left.');
      user['isVerified'] = true;
      return _ok({'verified': true});
    }
    if (path == '/auth/change-password') {
      if (googleOnlyPassword) {
        return _err(
          400,
          'This account signs in with Google, so it has no password to change.',
        );
      }
      return body['oldPassword'] == 'wrong'
          ? _err(400, 'Old password does not match')
          : _ok({'message': 'ok'});
    }
    if (path == '/user/me' && req.method == 'DELETE') {
      if (failDelete) return _err(500, 'Could not delete the account');
      tasks.clear();
      user = {'id': 'deleted', 'name': 'Guest', 'email': 'deleted@guest.local'};
      return _ok(null);
    }
    if (path == '/user/me/export') {
      return _ok({
        'exportedAt': '2026-11-30T10:00:00.000Z',
        'user': user,
        'goals': [],
        'tasks': tasks,
      });
    }
    if (path == '/user/me') {
      if (req.method == 'GET' && failMe) return _err(500, 'boom');
      if (req.method == 'PATCH') {
        if (failPlanning && body.containsKey('planning')) {
          return _err(500, 'planning failed');
        }
        user = {
          ...user,
          if (body.containsKey('name')) 'name': body['name'],
          if (body.containsKey('planning')) 'planning': body['planning'],
        };
      }
      return _ok(user);
    }
    if (path == '/goals' && req.method == 'GET') return _ok(goals);
    if (path == '/goals' && req.method == 'POST') {
      final g = {
        'id': 'goal${_seq++ + 100}',
        'title': body['title'],
        'description': null,
        'targetDate': body['targetDate'],
        'stats': {
          'total': 0,
          'completed': 0,
          'pending': 0,
          'missed': 0,
          'progress': 0,
        },
      };
      goals.insert(0, g);
      return _ok(g);
    }
    final gm = RegExp(r'^/goals/([^/]+)$').firstMatch(path);
    if (gm != null) {
      final i = goals.indexWhere((x) => x['id'] == gm.group(1));
      if (i < 0) return _err(404, 'Goal not found');
      if (req.method == 'DELETE') {
        goals.removeAt(i);
        return _ok(null);
      }
      if (req.method == 'PATCH') {
        if (failGoalPatch) return _err(400, 'Could not save the goal');
        goals[i] = {
          ...goals[i],
          'title': body['title'] ?? goals[i]['title'],
          'targetDate': body['targetDate'],
        };
        return _ok(goals[i]);
      }
    }
    if (serverDown && path.startsWith('/expenses')) {
      return _err(500, 'Something went wrong');
    }
    if (path == '/expenses' && req.method == 'GET') {
      final from = DateTime.tryParse(req.url.queryParameters['from'] ?? '');
      final to = DateTime.tryParse(req.url.queryParameters['to'] ?? '');
      final list =
          expenses.where((e) {
            final d = DateTime.parse(e['spentOn'] as String);
            return (from == null || !d.isBefore(from)) &&
                (to == null || d.isBefore(to));
          }).toList()..sort(
            (a, b) =>
                (b['spentOn'] as String).compareTo(a['spentOn'] as String),
          );
      return _ok(list);
    }
    if (path == '/expenses' && req.method == 'POST') {
      final amount = body['amount'];
      if (amount is! int || amount < 1) return _err(400, 'Invalid amount');
      final e = <String, dynamic>{
        'id': 'exp${_seq++}',
        'amount': amount,
        'category': body['category'] ?? 'other',
        'note': body['note'],
        'spentOn': body['spentOn'] ?? DateTime.now().toUtc().toIso8601String(),
      };
      expenses.add(e);
      return _ok(e);
    }
    final em = RegExp(r'^/expenses/([^/]+)$').firstMatch(path);
    if (em != null) {
      final i = expenses.indexWhere((x) => x['id'] == em.group(1));
      if (i < 0) return _err(404, 'Expense not found');
      if (req.method == 'DELETE') {
        expenses.removeAt(i);
        return _ok(null);
      }
      if (req.method == 'PATCH') {
        expenses[i] = {
          ...expenses[i],
          for (final k in ['amount', 'category', 'note', 'spentOn'])
            if (body.containsKey(k)) k: body[k],
        };
        return _ok(expenses[i]);
      }
    }
    if (serverDown && path.startsWith('/ledger')) {
      return _err(500, 'Something went wrong');
    }
    if (path == '/ledger' && req.method == 'GET') {
      return _ok(
        [...ledger]
          ..sort((a, b) => (b['on'] as String).compareTo(a['on'] as String)),
      );
    }
    if (path == '/ledger' && req.method == 'POST') {
      final amount = body['amount'];
      final person = ((body['person'] as String?) ?? '').trim();
      if (amount is! int || amount < 1) return _err(400, 'Invalid amount');
      if (person.isEmpty || person.length > 60) {
        return _err(400, 'Invalid name');
      }
      if (!['lent', 'borrowed', 'received', 'paid'].contains(body['kind'])) {
        return _err(400, 'Invalid kind');
      }
      final e = <String, dynamic>{
        'id': 'led${_seq++}',
        'person': person,
        'kind': body['kind'],
        'amount': amount,
        'note': body['note'],
        'on': body['on'] ?? DateTime.now().toUtc().toIso8601String(),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      };
      ledger.add(e);
      return _ok(e);
    }
    if (path == '/ledger/person' && req.method == 'PATCH') {
      final from = ((body['from'] as String?) ?? '').trim().toLowerCase();
      var count = 0;
      for (final e in ledger) {
        if ((e['person'] as String).trim().toLowerCase() == from) {
          e['person'] = (body['to'] as String).trim();
          count++;
        }
      }
      return count == 0
          ? _err(404, 'Person not found')
          : _ok({'updated': count});
    }
    if (path == '/ledger/person' && req.method == 'DELETE') {
      final name = (req.url.queryParameters['name'] ?? '').trim().toLowerCase();
      final before = ledger.length;
      ledger.removeWhere(
        (e) => (e['person'] as String).trim().toLowerCase() == name,
      );
      return before == ledger.length
          ? _err(404, 'Person not found')
          : _ok({'deleted': before - ledger.length});
    }
    final lm = RegExp(r'^/ledger/([^/]+)$').firstMatch(path);
    if (lm != null) {
      final i = ledger.indexWhere((x) => x['id'] == lm.group(1));
      if (i < 0) return _err(404, 'Entry not found');
      if (req.method == 'DELETE') {
        ledger.removeAt(i);
        return _ok(null);
      }
      if (req.method == 'PATCH') {
        ledger[i] = {
          ...ledger[i],
          for (final k in ['person', 'kind', 'amount', 'note', 'on'])
            if (body.containsKey(k)) k: body[k],
        };
        return _ok(ledger[i]);
      }
    }
    if (serverDown && path.startsWith('/notes')) {
      return _err(500, 'Something went wrong');
    }
    if (path == '/notes' && req.method == 'GET') {
      final list = [...notes]
        ..sort((a, b) {
          if (a['pinned'] != b['pinned']) return a['pinned'] == true ? -1 : 1;
          return (b['updatedAt'] as String).compareTo(a['updatedAt'] as String);
        });
      return _ok(list);
    }
    if (path == '/notes' && req.method == 'POST') {
      final clientId = body['clientId'] as String?;
      if (clientId != null &&
          !RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(clientId)) {
        return _err(400, 'Invalid clientId');
      }
      if (clientId != null) {
        final same = notes.where((x) => x['clientId'] == clientId);
        if (same.isNotEmpty) return _ok(same.first); // a retried create
      }
      final fields = _noteFields(body);
      if (fields == null) return _err(400, 'Invalid note');
      final now = DateTime.now().toUtc().toIso8601String();
      final note = <String, dynamic>{
        'id': 'note${_seq++}',
        'userId': user['id'],
        'clientId': clientId,
        'title': '',
        'body': '',
        'items': <Map<String, dynamic>>[],
        'color': null,
        'pinned': false,
        ...fields,
        'createdAt': now,
        'updatedAt': now,
      };
      if (_noteEmpty(note)) {
        return _err(400, 'A note needs a title, some text or an item');
      }
      notes.add(note);
      return _ok(note, 201);
    }
    final nm = RegExp(r'^/notes/([^/]+)$').firstMatch(path);
    if (nm != null) {
      final i = notes.indexWhere((x) => x['id'] == nm.group(1));
      if (i < 0) return _err(404, 'Note not found');
      if (req.method == 'DELETE') {
        notes.removeAt(i);
        return _ok(null);
      }
      if (req.method == 'PATCH') {
        final fields = _noteFields(body);
        if (fields == null) return _err(400, 'Invalid note');
        final next = {...notes[i], ...fields};
        if (_noteEmpty(next)) {
          return _err(400, 'A note needs a title, some text or an item');
        }
        next['updatedAt'] = DateTime.now().toUtc().toIso8601String();
        notes[i] = next;
        return _ok(next);
      }
    }
    if (serverDown &&
        (path.startsWith('/tasks') || path.startsWith('/goals'))) {
      return _err(500, 'Something went wrong');
    }
    if (path == '/tasks' && req.method == 'GET') return _ok(tasks);
    if (path == '/tasks' && req.method == 'POST') {
      if (((body['title'] as String?) ?? '').trim().isEmpty) {
        return _err(400, 'Title is required');
      }
      final t = {
        'id': 'id${_seq++}',
        'title': body['title'],
        'description': body['description'],
        'priority': body['priority'],
        'dueAt': body['dueAt'],
        'remindBefore': body['remindBefore'],
        'remindAfter': body['remindAfter'] ?? 0,
        'repeat': body['repeat'] ?? 'none',
        'status': 'pending',
        'goalId': body['goalId'],
        'anchor': body['anchor'],
        'snoozedUntil': null,
      };
      tasks.add(t);
      return _ok(t);
    }
    final sn = RegExp(r'^/tasks/([^/]+)/snooze$').firstMatch(path);
    if (sn != null && req.method == 'POST') {
      if (snoozeGate != null) await snoozeGate!.future;
      if (failSnooze) return _err(400, 'Snooze failed');
      final i = tasks.indexWhere((x) => x['id'] == sn.group(1));
      if (i < 0) return _err(404, 'Task not found');
      final t = tasks[i];
      if (t['status'] == 'completed') {
        return _err(400, 'Only pending tasks can be snoozed');
      }
      t['snoozedUntil'] = DateTime.now()
          .add(Duration(minutes: body['minutes'] as int))
          .toUtc()
          .toIso8601String();
      return _ok(t);
    }
    final m = RegExp(r'^/tasks/([^/]+)(/complete|/reopen)?$').firstMatch(path);
    if (m != null) {
      final i = tasks.indexWhere((x) => x['id'] == m.group(1));
      if (i < 0) return _err(404, 'Task not found');
      final t = tasks[i];
      if (req.method == 'DELETE') {
        tasks.remove(t);
        return _ok(null);
      }
      if (m.group(2) == '/complete') {
        t['status'] = 'completed';
        t['completedAt'] = DateTime.now().toUtc().toIso8601String();
        // like the real server: completing a repeating task creates the next occurrence
        final step = {'daily': 1, 'weekly': 7}[t['repeat']];
        if (step != null) {
          var next = DateTime.parse(t['dueAt'] as String)
              .add(Duration(days: step));
          while (!next.isAfter(DateTime.now())) {
            next = next.add(Duration(days: step));
          }
          tasks.add({
            ...t,
            'id': 'id${_seq++}',
            'status': 'pending',
            'completedAt': null,
            'snoozedUntil': null,
            'dueAt': next.toUtc().toIso8601String(),
          });
        }
      }
      if (m.group(2) == '/reopen') {
        t['status'] = 'pending';
        t['completedAt'] = null;
      }
      if (m.group(2) != null) {
        t['snoozedUntil'] =
            null; // the server clears a snooze on complete/reopen
      }
      if (req.method == 'PATCH' && m.group(2) == null) {
        t.addAll(body);
        // like the real server: a new time without an anchor unties the task from its prayer
        if (body.containsKey('dueAt') && !body.containsKey('anchor')) {
          t['anchor'] = null;
        }
      }
      return _ok(t);
    }
    return http.Response('{}', 404);
  }

  static const _noteKeys = {
    'clientId',
    'title',
    'body',
    'items',
    'color',
    'pinned',
  };

  /// The note fields of a create / update body (trimmed like the server); null = invalid (400).
  Map<String, dynamic>? _noteFields(Map<String, dynamic> body) {
    if (body.keys.any((k) => !_noteKeys.contains(k))) return null;
    final out = <String, dynamic>{};
    if (body.containsKey('title')) {
      final t = ((body['title'] as String?) ?? '').trim();
      if (t.length > 200) return null;
      out['title'] = t;
    }
    if (body.containsKey('body')) {
      final b = (body['body'] as String?) ?? '';
      if (b.length > 20000) return null;
      out['body'] = b;
    }
    if (body.containsKey('items')) {
      final items = body['items'] as List;
      if (items.length > 200) return null;
      out['items'] = [
        for (final e in items)
          {
            'text': ((e as Map)['text'] as String).trim(),
            'done': e['done'] == true,
          },
      ];
      if ((out['items'] as List).any(
        (e) => (e['text'] as String).length > 500,
      )) {
        return null;
      }
    }
    if (body.containsKey('color')) {
      final c = body['color'];
      if (c != null &&
          !['sky', 'aqua', 'navy', 'amber', 'rose', 'slate'].contains(c)) {
        return null;
      }
      out['color'] = c;
    }
    if (body.containsKey('pinned')) out['pinned'] = body['pinned'] == true;
    return out;
  }

  static bool _noteEmpty(Map<String, dynamic> n) =>
      (n['title'] as String).trim().isEmpty &&
      (n['body'] as String).trim().isEmpty &&
      (n['items'] as List).every(
        (e) => ((e as Map)['text'] as String).trim().isEmpty,
      );

  /// Seeds a note as the server stores it.
  Map<String, dynamic> addNote({
    String title = '',
    String body = '',
    List<Map<String, dynamic>> items = const [],
    String? color,
    bool pinned = false,
    DateTime? updatedAt,
  }) {
    final at = (updatedAt ?? DateTime.now()).toUtc().toIso8601String();
    final n = <String, dynamic>{
      'id': 'seednote${notes.length}',
      'userId': user['id'],
      'clientId': null,
      'title': title,
      'body': body,
      'items': items,
      'color': color,
      'pinned': pinned,
      'createdAt': at,
      'updatedAt': at,
    };
    notes.add(n);
    return n;
  }

  /// Seeds a goal with server-computed stats (total = completed + pending + missed).
  Map<String, dynamic> addGoal(
    String title, {
    DateTime? target,
    int completed = 0,
    int pending = 0,
    int missed = 0,
  }) {
    final total = completed + pending + missed;
    final g = {
      'id': 'goal${goals.length}',
      'title': title,
      'description': null,
      'targetDate': target?.toUtc().toIso8601String(),
      'stats': {
        'total': total,
        'completed': completed,
        'pending': pending,
        'missed': missed,
        'progress': total == 0 ? 0 : (completed / total * 100).round(),
      },
    };
    goals.add(g);
    return g;
  }

  Map<String, dynamic> addTask(
    String title, {
    DateTime? due,
    String? goalId,
    bool done = false,
  }) {
    final t = {
      'id': 'seed${tasks.length}',
      'title': title,
      'description': null,
      'priority': 'medium',
      'dueAt': (due ?? DateTime.now().add(const Duration(hours: 2)))
          .toUtc()
          .toIso8601String(),
      'remindBefore': 0,
      'repeat': 'none',
      'status': done ? 'completed' : 'pending',
      if (done) 'completedAt': DateTime.now().toUtc().toIso8601String(),
      'goalId': goalId,
      'snoozedUntil': null,
    };
    tasks.add(t);
    return t;
  }
}
