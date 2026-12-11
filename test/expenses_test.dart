import 'package:app/l10n/lang.dart';
import 'package:app/screens/expenses_screen.dart';
import 'package:app/theme.dart';
import 'package:app/utils/expenses.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Expense ex(String id, int amount, ExpenseCategory c, DateTime at) =>
    Expense(id: id, amount: amount, category: c, spentOn: at);

void main() {
  tearDown(() => appLang.value = AppLang.en);

  group('utils', () {
    test('groupDigits uses the Bangladeshi 1,25,000 grouping', () {
      expect(groupDigits(5), '5');
      expect(groupDigits(1250), '1,250');
      expect(groupDigits(125000), '1,25,000');
      expect(groupDigits(12345678), '1,23,45,678');
    });

    test('parseAmount takes Bangla digits, commas and ৳; rejects the rest', () {
      expect(parseAmount('১,২৫০'), 1250);
      expect(parseAmount('৳ 1 250'), 1250);
      expect(parseAmount('0'), isNull);
      expect(parseAmount('12.5'), isNull);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount('10000001'), isNull);
      expect(parseAmount('10000000'), 10000000);
    });

    test('summarize and groupByDay', () {
      final d = DateTime(2026, 12, 5, 10);
      final items = [
        ex('a', 500, ExpenseCategory.bazar, d),
        ex('b', 8000, ExpenseCategory.rent, d),
        ex(
          'c',
          300,
          ExpenseCategory.bazar,
          d.subtract(const Duration(days: 1)),
        ),
      ];
      final s = summarize(items);
      expect(s.total, 8800);
      expect(s.of(ExpenseCategory.bazar).amount, 800);
      expect(s.of(ExpenseCategory.bazar).count, 2);
      expect(s.of(ExpenseCategory.other).amount, 0);
      final days = groupByDay(items);
      expect(days.length, 2);
      expect(days.first.total, 8500);
    });

    test('monthRange wraps December and instantForDay keeps today as now', () {
      final (from, to) = monthRange(2026, 12);
      expect(from, DateTime(2026, 12, 1));
      expect(to, DateTime(2027, 1, 1));
      final now = DateTime(2026, 12, 11, 15, 30);
      expect(instantForDay(DateTime(2026, 12, 11), now), now);
      expect(
        instantForDay(DateTime(2026, 12, 3), now),
        DateTime(2026, 12, 3, 12),
      );
    });
  });

  group('screen', () {
    late FakeServer server;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      server = FakeServer();
    });

    Future<void> open(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(
        width,
        2400,
      ); // test fonts are wide, so the sheet is tall
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const ExpensesScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    }

    Map<String, dynamic> seed(String id, int amount, String cat, DateTime at) =>
        {
          'id': id,
          'amount': amount,
          'category': cat,
          'note': null,
          'spentOn': at.toUtc().toIso8601String(),
        };

    String total(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('month-total'))).data!;

    testWidgets('add, edit and delete keep the month total right', (
      tester,
    ) async {
      await http.runWithClient(() async {
        final now = DateTime.now();
        final at = DateTime(now.year, now.month, now.day, 9);
        server.expenses.addAll([
          seed('e1', 1200, 'bazar', at),
          seed('e2', 8000, 'rent', at),
        ]);
        await open(tester, 360);
        expect(total(tester), '৳9,200');
        expect(find.byKey(const ValueKey('tile-rent')), findsOneWidget);

        // add
        await tester.tap(find.byKey(const ValueKey('add-expense')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const ValueKey('expense-save')));
        await tester.pump();
        expect(
          find.textContaining('whole taka'),
          findsOneWidget,
        ); // empty → error
        await tester.enterText(
          find.byKey(const ValueKey('expense-amount')),
          '2,500',
        );
        await tester.tap(find.byKey(const ValueKey('expense-save')));
        await tester.pump(const Duration(milliseconds: 800));
        expect(total(tester), '৳11,700');
        expect(server.expenses.length, 3);

        // edit
        await tester.tap(find.byKey(const ValueKey('expense-e1')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.enterText(
          find.byKey(const ValueKey('expense-amount')),
          '1500',
        );
        await tester.tap(find.byKey(const ValueKey('expense-save')));
        await tester.pump(const Duration(milliseconds: 800));
        expect(total(tester), '৳12,000');

        // delete
        await tester.tap(find.byKey(const ValueKey('delete-e2')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Delete').last);
        await tester.pump(const Duration(milliseconds: 800));
        expect(total(tester), '৳4,000');
        expect(server.expenses.length, 2);
      }, server.client);
    });

    testWidgets('other months are filtered; empty state shows', (tester) async {
      await http.runWithClient(() async {
        final now = DateTime.now();
        server.expenses.add(
          seed('old', 700, 'bazar', DateTime(now.year, now.month - 1, 10, 12)),
        );
        await open(tester, 360);
        expect(find.text('No expenses this month'), findsOneWidget);
        expect(total(tester), '৳0');
        await tester.tap(find.byKey(const ValueKey('prev-month')));
        await tester.pump(const Duration(milliseconds: 600));
        expect(total(tester), '৳700');
      }, server.client);
    });

    for (final width in [320.0, 360.0]) {
      testWidgets('Bangla at ${width}dp has no overflow', (tester) async {
        await http.runWithClient(() async {
          appLang.value = AppLang.bn;
          final now = DateTime.now();
          server.expenses.addAll([
            for (final c in ExpenseCategory.values)
              seed(
                'x${c.name}',
                123456,
                c.name,
                DateTime(now.year, now.month, now.day, 9),
              ),
          ]);
          await open(tester, width);
          expect(tester.takeException(), isNull);
          expect(total(tester), '৳৮,৬৪,১৯২');
          await tester.tap(find.byKey(const ValueKey('add-expense')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull);
        }, server.client);
      });
    }

    testWidgets('a category opens its own list with dates; chips filter', (
      tester,
    ) async {
      await http.runWithClient(() async {
        final now = DateTime.now();
        server.expenses.addAll([
          seed('b1', 400, 'bazar', DateTime(now.year, now.month, now.day, 9)),
          seed('b2', 600, 'bazar', DateTime(now.year, now.month, 1, 12)),
          seed('u1', 900, 'utilities', DateTime(now.year, now.month, 1, 12)),
        ]);
        await open(tester, 360);
        expect(total(tester), '৳1,900');

        // the filter chips narrow the list and show that category's total
        await tester.ensureVisible(find.byKey(const ValueKey('filter-bazar')));
        await tester.tap(find.byKey(const ValueKey('filter-bazar')));
        await tester.pump();
        expect(find.byKey(const ValueKey('expense-u1')), findsNothing);
        expect(find.byKey(const ValueKey('expense-b1')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('filter-total'))).data,
          '৳1,000',
        );
        await tester.tap(
          find.byKey(const ValueKey('filter-bazar')),
        ); // toggles off
        await tester.pump();
        expect(find.byKey(const ValueKey('expense-u1')), findsOneWidget);

        // tapping the bazar tile opens only bazar entries, with their dates
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('open-tile-bazar')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('category-total')))
              .data,
          '৳1,000',
        );
        expect(find.byKey(const ValueKey('expense-b2')), findsOneWidget);
        expect(find.byKey(const ValueKey('expense-u1')), findsNothing);
        expect(find.textContaining('${now.year}'), findsWidgets);
      }, server.client);
    });

    testWidgets('a failing server shows a retry', (tester) async {
      await http.runWithClient(() async {
        server.serverDown = true;
        await open(tester, 360);
        expect(find.byKey(const ValueKey('retry-expenses')), findsOneWidget);
      }, server.client);
    });
  });
}
