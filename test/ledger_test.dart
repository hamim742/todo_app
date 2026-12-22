import 'package:app/l10n/lang.dart';
import 'package:app/main.dart' show messengerKey;
import 'package:app/screens/ledger_screen.dart';
import 'package:app/services/app_links.dart' as links;
import 'package:app/theme.dart';
import 'package:app/utils/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

LedgerEntry le(
  String id,
  String person,
  LedgerKind kind,
  int amount, {
  int daysAgo = 0,
}) => LedgerEntry(
  id: id,
  person: person,
  kind: kind,
  amount: amount,
  on: DateTime(2026, 12, 10).subtract(Duration(days: daysAgo)),
);

void main() {
  tearDown(() => appLang.value = AppLang.en);

  group('model', () {
    test('balance = lent - received - borrowed + paid', () {
      final p = groupPeople([
        le('1', 'Rahim', LedgerKind.lent, 5000),
        le('2', 'Rahim', LedgerKind.received, 2000),
        le('3', 'Rahim', LedgerKind.borrowed, 300),
        le('4', 'Rahim', LedgerKind.paid, 100),
      ]).single;
      expect(p.balance, 2800);
    });

    test(
      'people group case-insensitively by trimmed name, latest spelling',
      () {
        final people = groupPeople([
          le('1', 'rahim', LedgerKind.lent, 1000, daysAgo: 5),
          le('2', ' Rahim ', LedgerKind.received, 400),
          le('3', 'Karim', LedgerKind.borrowed, 300),
        ]);
        expect(people.length, 2);
        final r = people.firstWhere((p) => p.key == 'rahim');
        expect(r.name, 'Rahim');
        expect(r.entries.length, 2);
        expect(r.balance, 600);
      },
    );

    test('sorted by largest absolute balance, settled last; totals', () {
      final people = groupPeople([
        le('1', 'A', LedgerKind.lent, 500),
        le('2', 'B', LedgerKind.borrowed, 900),
        le('3', 'C', LedgerKind.lent, 200),
        le('4', 'C', LedgerKind.received, 200),
      ]);
      expect([for (final p in people) p.name], ['B', 'A', 'C']);
      expect(people.last.settled, isTrue);
      final t = ledgerTotals(people);
      expect(t.toGet, 500);
      expect(t.toOwe, 900);
    });

    test('settle-up prefill is the remaining balance', () {
      expect(settleUp(3000)!.kind, LedgerKind.received);
      expect(settleUp(3000)!.amount, 3000);
      expect(settleUp(-300)!.kind, LedgerKind.paid);
      expect(settleUp(-300)!.amount, 300);
      expect(settleUp(0), isNull);
    });

    test('sentences and reminder in Bangla and English', () {
      expect(balanceSentence('Karim', -300), 'You owe Karim 300 taka');
      expect(balanceSentence('Rahim', 3000), 'Rahim will pay you 3,000 taka');
      appLang.value = AppLang.bn;
      expect(balanceSentence('রহিম', 3000), 'রহিম আপনাকে ৩,০০০ টাকা দেবে');
      expect(balanceSentence('করিম', -300), 'আপনি করিমকে ৩০০ টাকা দেবেন');
      expect(balanceSentence('এশা', 0), 'এশার সাথে হিসাব মিটে গেছে');
      expect(balanceSentence('Kasem', 0), 'Kasem-এর সাথে হিসাব মিটে গেছে');
      expect(
        reminderMessage('রহিম', 3000),
        startsWith('আসসালামু আলাইকুম, আপনার কাছে আমার ৩,০০০ টাকা পাওনা আছে'),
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
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(Brightness.light),
          home: const LedgerScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    }

    void seed(
      String id,
      String person,
      String kind,
      int amount, [
      int ago = 0,
    ]) => server.ledger.add({
      'id': id,
      'person': person,
      'kind': kind,
      'amount': amount,
      'note': null,
      'on': DateTime.now()
          .subtract(Duration(days: ago))
          .toUtc()
          .toIso8601String(),
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });

    String text(WidgetTester t, String key) =>
        t.widget<Text>(find.byKey(ValueKey(key))).data!;

    Future<void> settle(WidgetTester tester, [int ms = 500]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
    }

    testWidgets('empty state, then add with validation and suggestions', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await open(tester, 360);
        expect(find.text('No loans yet'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('add-ledger')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('ledger-save')));
        await tester.pump();
        expect(find.text('Enter a name'), findsOneWidget);
        expect(find.textContaining('whole taka'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('ledger-person')),
          'Rahim',
        );
        await tester.enterText(
          find.byKey(const ValueKey('ledger-amount')),
          '৩,০০০',
        );
        await tester.tap(find.byKey(const ValueKey('ledger-save')));
        await tester.pump(const Duration(milliseconds: 800));
        expect(server.ledger.length, 1);
        expect(server.ledger.first['kind'], 'lent');
        expect(server.ledger.first['amount'], 3000);
        expect(text(tester, 'ledger-get-total'), '৳3,000');
        expect(text(tester, 'ledger-owe-total'), '৳0');

        // a second entry picks the existing name from the suggestions
        await tester.tap(find.byKey(const ValueKey('add-ledger')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('kind-borrowed')));
        await tester.enterText(
          find.byKey(const ValueKey('ledger-person')),
          'rah',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('suggest-rahim')));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('ledger-amount')),
          '500',
        );
        await tester.tap(find.byKey(const ValueKey('ledger-save')));
        await tester.pump(const Duration(milliseconds: 800));
        expect(server.ledger.last['person'], 'Rahim');
        expect(text(tester, 'ledger-get-total'), '৳2,500');
      }, server.client);
    });

    testWidgets(
      'person page: settle up prefill, reminder, edit, delete, rename',
      (tester) async {
        await http.runWithClient(() async {
          seed('a', 'Rahim', 'lent', 3000, 3);
          seed('b', 'rahim', 'received', 500, 1);
          seed('c', 'Karim', 'borrowed', 300);
          await open(tester, 360);
          expect(text(tester, 'ledger-get-total'), '৳2,500');
          expect(text(tester, 'ledger-owe-total'), '৳300');
          await tester.tap(find.byKey(const ValueKey('person-rahim')));
          await settle(tester);
          expect(
            text(tester, 'balance-sentence'),
            'rahim will pay you 2,500 taka',
          );

          // reminder goes to the share sheet
          String? shared;
          final old = links.shareText;
          links.shareText = (t) async {
            shared = t;
            return true;
          };
          addTearDown(() => links.shareText = old);
          await tester.tap(find.byKey(const ValueKey('send-reminder')));
          await tester.pump();
          expect(shared, contains('2,500 taka'));

          // settle up pre-fills the remaining balance
          await tester.tap(find.byKey(const ValueKey('settle-up')));
          await settle(tester);
          expect(
            tester
                .widget<TextField>(find.byKey(const ValueKey('ledger-amount')))
                .controller!
                .text,
            '2500',
          );
          await tester.tap(find.byKey(const ValueKey('ledger-save')));
          await tester.pump(const Duration(milliseconds: 800));
          expect(server.ledger.last['kind'], 'received');
          expect(text(tester, 'balance-sentence'), contains('All settled'));
          expect(find.byKey(const ValueKey('settle-up')), findsNothing);

          // edit an entry
          await tester.tap(find.byKey(const ValueKey('ledger-a')));
          await settle(tester);
          await tester.enterText(
            find.byKey(const ValueKey('ledger-amount')),
            '3500',
          );
          await tester.tap(find.byKey(const ValueKey('ledger-save')));
          await tester.pump(const Duration(milliseconds: 800));
          expect(
            server.ledger.firstWhere((e) => e['id'] == 'a')['amount'],
            3500,
          );

          // delete an entry (confirm dialog)
          await tester.tap(find.byKey(const ValueKey('delete-ledger-b')));
          await settle(tester);
          await tester.tap(find.text('Delete').last);
          await tester.pump(const Duration(milliseconds: 800));
          expect(server.ledger.any((e) => e['id'] == 'b'), isFalse);

          // rename: case-insensitive, and we stay on the (renamed) person's page
          await tester.tap(find.byKey(const ValueKey('rename-person')));
          await settle(tester);
          await tester.enterText(
            find.byKey(const ValueKey('rename-field')),
            'Rahim Uddin',
          );
          await tester.tap(find.byKey(const ValueKey('rename-save')));
          await tester.pump(const Duration(milliseconds: 800));
          expect(
            server.ledger.where((e) => e['person'] == 'Rahim Uddin').length,
            server.ledger.where((e) => e['id'] != 'c').length,
          );
          expect(
            find.byKey(const ValueKey('balance-sentence')),
            findsOneWidget,
          );
          expect(find.widgetWithText(AppBar, 'Rahim Uddin'), findsOneWidget);
          expect(find.byKey(const ValueKey('delete-person')), findsOneWidget);

          // delete the person: gone at once, server delete after the undo window
          await tester.tap(find.byKey(const ValueKey('delete-person')));
          await settle(tester);
          await tester.tap(find.text('Delete').last);
          await tester.pump(const Duration(milliseconds: 800));
          expect(
            find.byKey(const ValueKey('person-rahim uddin')),
            findsNothing,
          );
          expect(find.text('Undo'), findsWidgets);
          expect(server.ledger.length, greaterThan(1));
          await tester.pump(personUndoWindow);
          await tester.pump(const Duration(milliseconds: 800));
          expect(server.ledger.length, 1);
          expect(server.ledger.single['person'], 'Karim');
        }, server.client);
      },
    );

    testWidgets('balance chip says who pays whom and fits at 360dp', (
      tester,
    ) async {
      await http.runWithClient(() async {
        appLang.value = AppLang.bn;
        seed('a', 'রহিম', 'lent', 5000);
        seed('b', 'করিম', 'borrowed', 2000);
        await open(tester, 360);
        expect(tester.takeException(), isNull);
        String chip(String key) => tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(ValueKey('balance-chip-$key')),
                matching: find.byType(Text),
              ),
            )
            .data!;
        expect(chip('রহিম'), 'আপনাকে দেবে ৳৫,০০০');
        expect(chip('করিম'), 'আপনি দেবেন ৳২,০০০');
        expect(
          tester.getSize(find.byKey(const ValueKey('balance-chip-রহিম'))).width,
          lessThanOrEqualTo(140),
        );
        appLang.value = AppLang.en;
        await tester.pumpWidget(const SizedBox());
        await open(tester, 360);
        expect(chip('রহিম'), 'Owes you ৳5,000');
        expect(chip('করিম'), 'You owe ৳2,000');
      }, server.client);
    });

    testWidgets('renaming onto an existing name asks before merging', (
      tester,
    ) async {
      await http.runWithClient(() async {
        seed('a', 'Rahim', 'lent', 300, 2);
        seed('b', 'Rahim Uddin', 'lent', 1000, 1);
        await open(tester, 360);
        await tester.tap(find.byKey(const ValueKey('person-rahim uddin')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('rename-person')));
        await settle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('rename-field')),
          ' rahim ',
        );
        await tester.tap(find.byKey(const ValueKey('rename-save')));
        await settle(tester);
        expect(find.textContaining('(Rahim, ৳300)'), findsOneWidget);
        // cancel: nothing changes
        await tester.tap(find.text('Cancel').last);
        await settle(tester);
        expect(
          server.ledger.firstWhere((e) => e['id'] == 'b')['person'],
          'Rahim Uddin',
        );
        // merge
        await tester.tap(find.byKey(const ValueKey('rename-save')));
        await settle(tester);
        await tester.tap(find.text('Merge').last);
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 800));
        expect(server.ledger.every((e) => e['person'] == 'rahim'), isTrue);
        // still on the (merged) person's page
        expect(text(tester, 'balance-sentence'), contains('1,300 taka'));
      }, server.client);
    });

    testWidgets(
      'repaying more than owed warns, offers the rest, saves anyway',
      (tester) async {
        await http.runWithClient(() async {
          appLang.value = AppLang.bn;
          seed('a', 'রহিম', 'lent', 800);
          await open(tester, 360);
          await tester.tap(find.byKey(const ValueKey('person-রহিম')));
          await settle(tester);
          await tester.tap(find.byKey(const ValueKey('add-person-entry')));
          await settle(tester);
          await tester.tap(find.byKey(const ValueKey('kind-received')));
          await tester.enterText(
            find.byKey(const ValueKey('ledger-amount')),
            '1000',
          );
          await tester.pump();
          expect(
            find.text('বাকি মাত্র ৳৮০০ — বেশি দিলে উল্টো দেনা হবে'),
            findsOneWidget,
          );
          // the chip fills what is left and the warning goes away
          await tester.tap(find.byKey(const ValueKey('ledger-fill-remaining')));
          await tester.pump();
          expect(
            tester
                .widget<TextField>(find.byKey(const ValueKey('ledger-amount')))
                .controller!
                .text,
            '৮০০', // Bangla UI: Bangla digits in the field too
          );
          expect(
            find.byKey(const ValueKey('ledger-over-warning')),
            findsNothing,
          );
          // more again: first Save only confirms, the second saves anyway
          await tester.enterText(
            find.byKey(const ValueKey('ledger-amount')),
            '1000',
          );
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('ledger-save')));
          await tester.pump(const Duration(milliseconds: 300));
          expect(server.ledger.length, 1);
          expect(find.text('তবুও সেভ করুন'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('ledger-save')));
          await tester.pump(const Duration(milliseconds: 800));
          expect(server.ledger.length, 2);
          expect(server.ledger.last['amount'], 1000);
        }, server.client);
      },
    );

    testWidgets('a repayment to someone with no balance that way warns', (
      tester,
    ) async {
      await http.runWithClient(() async {
        seed('a', 'Karim', 'lent', 500);
        await open(tester, 360);
        await tester.tap(find.byKey(const ValueKey('person-karim')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('add-person-entry')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('kind-paid')));
        await tester.enterText(
          find.byKey(const ValueKey('ledger-amount')),
          '100',
        );
        await tester.pump();
        expect(
          find.byKey(const ValueKey('ledger-over-warning')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ledger-fill-remaining')),
          findsNothing,
        );
      }, server.client);
    });

    testWidgets('deleting a person can be undone within the window', (
      tester,
    ) async {
      await http.runWithClient(() async {
        seed('a', 'Rahim', 'lent', 300, 2);
        seed('b', 'Rahim', 'received', 100, 1);
        seed('c', 'Karim', 'lent', 50);
        await open(tester, 360);
        await tester.tap(find.byKey(const ValueKey('person-rahim')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('delete-person')));
        await settle(tester);
        await tester.tap(find.text('Delete').last);
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.byKey(const ValueKey('person-rahim')), findsNothing);
        expect(text(tester, 'ledger-get-total'), '৳50');
        await tester.pump(const Duration(milliseconds: 800));
        await tester.tap(find.byType(SnackBarAction).last);
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(personUndoWindow);
        await tester.pump(const Duration(milliseconds: 800));
        expect(server.ledger.length, 3);
        expect(find.byKey(const ValueKey('person-rahim')), findsOneWidget);
        expect(text(tester, 'ledger-get-total'), '৳250');
      }, server.client);
    });

    testWidgets('settled people are collapsed; search shows past 8 people', (
      tester,
    ) async {
      await http.runWithClient(() async {
        seed('s1', 'Done', 'lent', 100, 2);
        seed('s2', 'Done', 'received', 100);
        await open(tester, 360);
        expect(find.byKey(const ValueKey('ledger-search')), findsNothing);
        expect(find.byKey(const ValueKey('person-done')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('settled-section')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey('person-done')), findsOneWidget);
        for (var i = 0; i < 9; i++) {
          seed('p$i', 'Person$i', 'lent', 100 + i);
        }
        await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 800));
        expect(find.byKey(const ValueKey('ledger-search')), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('ledger-search')),
          'person3',
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('person-person3')), findsOneWidget);
        expect(find.byKey(const ValueKey('person-person4')), findsNothing);
      }, server.client);
    });

    for (final width in [320.0, 360.0]) {
      testWidgets('Bangla at ${width}dp has no overflow', (tester) async {
        await http.runWithClient(() async {
          appLang.value = AppLang.bn;
          seed('a', 'আব্দুর রহমান চৌধুরী ও পরিবার', 'lent', 12345678);
          seed('b', 'করিম', 'borrowed', 123456);
          await open(tester, width);
          expect(tester.takeException(), isNull);
          expect(text(tester, 'ledger-get-total'), '৳১,২৩,৪৫,৬৭৮');
          await tester.tap(find.byType(ListTile).first);
          await settle(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const ValueKey('settle-up')));
          await settle(tester);
          expect(tester.takeException(), isNull);
        }, server.client);
      });
    }

    testWidgets('a failing server shows a retry', (tester) async {
      await http.runWithClient(() async {
        server.serverDown = true;
        await open(tester, 360);
        expect(find.byKey(const ValueKey('retry-ledger')), findsOneWidget);
      }, server.client);
    });
  });
}
