import '../utils/expenses.dart';
import 'api_client.dart';

/// The expenses endpoints. `from` is inclusive, `to` exclusive (a month = [1st, next 1st)).
class ExpenseApi {
  ExpenseApi(this.api);
  final ApiClient api;

  Future<List<Expense>> list(DateTime from, DateTime to) async {
    final data = await api.get(
      '/expenses',
      query: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    return [
      for (final j in (data as List).cast<Map<String, dynamic>>())
        Expense.fromJson(j),
    ];
  }

  Future<Expense> add({
    required int amount,
    required ExpenseCategory category,
    String? note,
    required DateTime spentOn,
  }) async => Expense.fromJson(
    (await api.post(
          '/expenses',
          body: {
            'amount': amount,
            'category': category.name,
            if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
            'spentOn': spentOn.toUtc().toIso8601String(),
          },
        ))
        as Map<String, dynamic>,
  );

  /// `spentOn` is sent only when the day was changed, so editing an amount keeps the original time.
  Future<void> update(
    String id, {
    required int amount,
    required ExpenseCategory category,
    String? note,
    DateTime? spentOn,
  }) => api.patch(
    '/expenses/$id',
    body: {
      'amount': amount,
      'category': category.name,
      'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
      if (spentOn != null) 'spentOn': spentOn.toUtc().toIso8601String(),
    },
  );

  Future<void> delete(String id) => api.delete('/expenses/$id');
}
