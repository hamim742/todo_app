import '../utils/ledger.dart';
import 'api_client.dart';

/// The lending ledger endpoints (`/ledger`).
class LedgerApi {
  LedgerApi(this.api);
  final ApiClient api;

  /// Every entry, newest first.
  Future<List<LedgerEntry>> list() async {
    final data = await api.get('/ledger');
    return [
      for (final j in (data as List).cast<Map<String, dynamic>>())
        LedgerEntry.fromJson(j),
    ];
  }

  Future<LedgerEntry> add({
    required String person,
    required LedgerKind kind,
    required int amount,
    String? note,
    required DateTime on,
  }) async => LedgerEntry.fromJson(
    (await api.post(
      '/ledger',
      body: {
        'person': person.trim(),
        'kind': kind.name,
        'amount': amount,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        'on': on.toUtc().toIso8601String(),
      },
    )) as Map<String, dynamic>,
  );

  /// `on` is sent only when the day was changed, so editing an amount keeps the original time.
  Future<void> update(
    String id, {
    required String person,
    required LedgerKind kind,
    required int amount,
    String? note,
    DateTime? on,
  }) => api.patch(
    '/ledger/$id',
    body: {
      'person': person.trim(),
      'kind': kind.name,
      'amount': amount,
      'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
      if (on != null) 'on': on.toUtc().toIso8601String(),
    },
  );

  Future<void> delete(String id) => api.delete('/ledger/$id');

  /// Renames a person on all their entries (case-insensitive).
  Future<void> renamePerson(String from, String to) =>
      api.patch('/ledger/person', body: {'from': from.trim(), 'to': to.trim()});

  /// Removes every entry of one person.
  Future<void> deletePerson(String name) => api.delete(
    '/ledger/person?name=${Uri.encodeQueryComponent(name.trim())}',
  );
}
