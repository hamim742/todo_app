import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/note.dart';
import 'package:app/services/app_links.dart' as links;
import 'package:app/services/speech_service.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/note_time.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'fake_speech.dart';

Future<AppState> started() async {
  final s = AppState();
  await s.start();
  s.stopTicker();
  return s;
}

Future<void> inApp(FakeServer server, Future<void> Function() body) =>
    http.runWithClient(body, () => server.client());

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Note note(
  String id, {
  String title = '',
  String body = '',
  List<NoteItem> items = const [],
  bool pinned = false,
  int minutesAgo = 0,
}) {
  final at = DateTime(2026, 12, 20, 12).subtract(Duration(minutes: minutesAgo));
  return Note(
    id: id,
    title: title,
    body: body,
    items: items,
    pinned: pinned,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  // ---------------------------------------------------------------- model
  group('model', () {
    test('pinned first, then the most recently edited', () {
      final sorted = sortNotes([
        note('old', title: 'old', minutesAgo: 30),
        note('new', title: 'new', minutesAgo: 1),
        note('pin-old', title: 'pin old', pinned: true, minutesAgo: 90),
        note('pin-new', title: 'pin new', pinned: true, minutesAgo: 5),
      ]);
      expect(
        [for (final n in sorted) n.id],
        ['pin-new', 'pin-old', 'new', 'old'],
      );
    });

    test('search looks at the title, the text and the items, any case', () {
      final wifi = note('a', title: 'Home WIFI', body: 'name: Bari-5G');
      final list = note(
        'b',
        title: 'Bazar',
        items: const [NoteItem('Rice'), NoteItem('Eggs', done: true)],
      );
      expect(noteMatches(wifi, 'wifi'), isTrue);
      expect(noteMatches(wifi, 'bari'), isTrue);
      expect(noteMatches(list, 'EGG'), isTrue);
      expect(noteMatches(list, 'wifi'), isFalse);
      expect(noteMatches(list, '  '), isTrue);
      expect(
        noteMatches(note('c', body: 'ডাক্তারের নম্বর'), 'ডাক্তার'),
        isTrue,
      );
    });

    test('checklist on/off moves lines to items and back', () {
      expect(linesToItems('Milk\n\n  Eggs  \n'), const [
        NoteItem('Milk'),
        NoteItem('Eggs'),
      ]);
      expect(
        itemsToLines(const [
          NoteItem('Milk', done: true),
          NoteItem(' '),
          NoteItem('Eggs'),
        ]),
        'Milk\nEggs',
      );
    });

    test('share text: title, blank line, then the text or ☐ / ☑ lines', () {
      expect(
        noteShareText(note('a', title: 'Wi-Fi', body: 'Bari-5G\n')),
        'Wi-Fi\n\nBari-5G',
      );
      expect(
        noteShareText(
          note(
            'b',
            title: 'Bazar',
            items: const [NoteItem('Rice'), NoteItem('Eggs', done: true)],
          ),
        ),
        'Bazar\n\n☐ Rice\n☑ Eggs',
      );
      expect(noteShareText(note('c', body: 'just text')), 'just text');
    });

    test('JSON round trip in the server shape; headline falls back', () {
      final n = Note(
        id: 'n1',
        clientId: 'abcdef123456',
        title: '',
        body: '\n  first line\nsecond',
        color: 'amber',
        pinned: true,
        createdAt: DateTime(2026, 12, 1, 9),
        updatedAt: DateTime(2026, 12, 2, 9),
      );
      expect(Note.fromJson(n.toJson()).toJson(), n.toJson());
      expect(n.headline, 'first line');
      expect(
        Note.fromJson({...n.toJson(), 'color': 'green'}).color,
        isNull,
        reason: 'unknown colours are ignored',
      );
      expect(note('e', items: const [NoteItem('  ')]).isEmpty, isTrue);
    });

    group('times', () {
      final now = DateTime(2026, 12, 25, 19, 30);
      tearDown(() => appLang.value = AppLang.en);

      test('relative time in English', () {
        String r(DateTime d) => noteRelativeTime(d, now);
        expect(r(now.subtract(const Duration(seconds: 20))), 'Just now');
        expect(r(now.add(const Duration(minutes: 2))), 'Just now');
        expect(r(now.subtract(const Duration(minutes: 5))), '5 min ago');
        expect(r(DateTime(2026, 12, 25, 7, 4)), 'Today · 7:04 AM');
        expect(r(DateTime(2026, 12, 24, 9, 10)), 'Yesterday · 9:10 AM');
        expect(r(DateTime(2026, 12, 23, 23, 4)), 'Dec 23 · 11:04 PM');
        expect(r(DateTime(2025, 12, 23, 23, 4)), 'Dec 23, 2025');
      });

      test('relative and full time in Bangla, with Bangla digits', () {
        appLang.value = AppLang.bn;
        String r(DateTime d) => noteRelativeTime(d, now);
        expect(r(now.subtract(const Duration(seconds: 5))), 'এইমাত্র');
        expect(r(now.subtract(const Duration(minutes: 12))), '১২ মিনিট আগে');
        expect(
          noteRelativeTime(
            DateTime(2026, 12, 25, 19, 4),
            DateTime(2026, 12, 25, 22),
          ),
          'আজ · সন্ধ্যা ৭:০৪',
        );
        expect(r(DateTime(2026, 12, 24, 9, 10)), 'গতকাল · সকাল ৯:১০');
        expect(r(DateTime(2026, 12, 23, 23, 4)), '২৩ ডিসে · রাত ১১:০৪');
        expect(r(DateTime(2025, 12, 23, 23, 4)), '২৩ ডিসে ২০২৫');
        expect(
          noteFullTime(DateTime(2026, 12, 23, 19, 4)),
          'বুধবার, ২৩ ডিসেম্বর ২০২৬ · সন্ধ্যা ৭:০৪',
        );
        appLang.value = AppLang.en;
        expect(
          noteFullTime(DateTime(2026, 12, 23, 19, 4)),
          'Wednesday, December 23, 2026 · 7:04 PM',
        );
      });

      Note at(String id, DateTime d, {bool pinned = false, String? title}) =>
          Note(
            id: id,
            title: title ?? id,
            pinned: pinned,
            createdAt: d,
            updatedAt: d,
          );

      test(
        'sections: pinned, today, yesterday, this week, this month, months',
        () {
          final notes = sortNotesBy([
            at('pin', DateTime(2025, 1, 1), pinned: true),
            at('today', DateTime(2026, 12, 25, 8)),
            at('yesterday', DateTime(2026, 12, 24, 22)),
            at('week', DateTime(2026, 12, 20)),
            at('month', DateTime(2026, 12, 3)),
            at('nov', DateTime(2026, 11, 28)),
            at('nov2', DateTime(2026, 11, 2)),
            at('old', DateTime(2025, 3, 9)),
          ], NoteSort.edited);
          final g = groupNotes(notes, NoteSort.edited, now);
          expect(
            [for (final x in g) x.label],
            [
              'Pinned',
              'Today',
              'Yesterday',
              'This week',
              'This month',
              'November 2026',
              'March 2025',
            ],
          );
          expect([for (final x in g[5].notes) x.id], ['nov', 'nov2']);
          appLang.value = AppLang.bn;
          expect(
            [for (final x in groupNotes(notes, NoteSort.edited, now)) x.label],
            [
              'পিন করা',
              'আজ',
              'গতকাল',
              'এই সপ্তাহ',
              'এই মাস',
              'নভেম্বর ২০২৬',
              'মার্চ ২০২৫',
            ],
          );
          appLang.value = AppLang.en;
          final byTitle = groupNotes(
            sortNotesBy(notes, NoteSort.title),
            NoteSort.title,
            now,
          );
          expect([for (final x in byTitle) x.label], ['Pinned', 'All notes']);
        },
      );

      test('sort options: last edited, date created, title', () {
        final a = Note(
          id: 'a',
          title: 'banana',
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 20),
        );
        final b = Note(
          id: 'b',
          title: 'Apple',
          createdAt: DateTime(2026, 12, 10),
          updatedAt: DateTime(2026, 12, 11),
        );
        final c = Note(
          id: 'c',
          title: 'cherry',
          pinned: true,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        List<String> ids(NoteSort s) => [
          for (final x in sortNotesBy([a, b, c], s)) x.id,
        ];
        expect(ids(NoteSort.edited), ['c', 'a', 'b']);
        expect(ids(NoteSort.created), ['c', 'b', 'a']);
        expect(ids(NoteSort.title), ['c', 'b', 'a']);
      });

      test('words, characters and checklist progress', () {
        final n = note('w', title: 'Wi-Fi', body: 'name  Bari-5G\nrouter');
        expect(noteWordCount(n), 4);
        expect(
          noteCharCount(note('c', body: 'বাজার')),
          'বাজার'.characters.length,
        );
        expect(noteWordCount(note('e', body: '   ')), 0);
        expect(
          checklistProgress(const [
            NoteItem('a', done: true),
            NoteItem('b'),
            NoteItem(' ', done: true),
          ]),
          (done: 1, total: 2),
        );
      });
    });
  });

  // ---------------------------------------------------------------- offline-first state
  group('sync', () {
    setUp(() => SharedPreferences.setMockInitialValues({'notifAsked': true}));

    test('a note made offline is kept on the phone and sent later', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        final id = s.addNote(title: '  Wi-Fi ', body: 'Bari-5G');
        expect(id, startsWith('local-'));
        await s.flushOutbox();
        expect(server.notes, isEmpty);
        expect(s.pendingChanges, 1);
        expect(s.noteById(id)!.body, 'Bari-5G');

        // a new process on the same phone still has it
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final again = await started();
        expect([for (final n in again.notes) n.body], ['Bari-5G']);

        server.offline = false;
        await again.flushOutbox();
        expect(server.notes.length, 1);
        expect(server.notes.first['title'], 'Wi-Fi', reason: 'trimmed');
        expect(
          server.notes.first['clientId'],
          matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')),
        );
        expect(again.notes.single.id, server.notes.first['id']);
        expect(again.pendingChanges, 0);
        // the old local id still finds it (an open editor may hold it)
        expect(again.noteById(id)!.id, server.notes.first['id']);
      });
    });

    test('a create whose answer was lost is not made twice', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.loseResponse.add('POST /notes');
        final id = s.addNote(body: 'Gas bill number 12345');
        await s.flushOutbox();
        // the answer was lost, so the phone sent it again; the clientId made the second one a no-op
        expect(server.requests.where((r) => r == 'POST /notes').length, 2);
        expect(server.notes.length, 1);
        expect(s.pendingChanges, 0);
        expect(s.noteById(id)!.id, server.notes.first['id']);
      });
    });

    test('queued edits are merged into one request', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        final id = s.addNote(title: 'Bazar');
        s.updateNote(id, body: 'Rice');
        s.updateNote(id, body: 'Rice, eggs');
        s.updateNote(id, pinned: true, color: 'amber');
        await s.flushOutbox(); // still offline: nothing goes out
        expect(s.pendingChanges, 1, reason: 'folded into the unsent create');
        server.offline = false;
        await s.flushOutbox();
        expect(server.notes.single['body'], 'Rice, eggs');
        expect(server.notes.single['pinned'], isTrue);
        expect(server.notes.single['color'], 'amber');
        expect(
          server.requests.where((r) => r.startsWith('POST /notes')).length,
          1,
        );
        expect(
          server.requests.where((r) => r.startsWith('PATCH /notes')),
          isEmpty,
          reason: 'the create already carried every edit',
        );

        server.offline = true;
        s.updateNote(id, title: 'Bazar list');
        s.updateNote(id, body: 'Rice, eggs, oil');
        s.updateNote(id, color: null, clearColor: true);
        await s.flushOutbox();
        expect(s.pendingChanges, 1, reason: 'one update for the three edits');
        server.offline = false;
        await s.flushOutbox();
        final sid = server.notes.single['id'];
        expect(
          server.requests.where((r) => r == 'PATCH /notes/$sid').length,
          1,
        );
        expect(server.bodies['PATCH /notes/$sid'], {
          'title': 'Bazar list',
          'body': 'Rice, eggs, oil',
          'color': null,
        });
        expect(server.notes.single['color'], isNull);
        expect(s.notes.single.title, 'Bazar list');
      });
    });

    test('notes come with refresh and are cached per account', () async {
      final server = FakeServer()
        ..addNote(title: 'Old', updatedAt: DateTime(2026, 12, 1))
        ..addNote(title: 'Pinned', pinned: true, updatedAt: DateTime(2026, 11))
        ..addNote(title: 'New', updatedAt: DateTime(2026, 12, 20));
      await inApp(server, () async {
        final s = await started();
        expect(
          [for (final n in s.sortedNotes) n.title],
          ['Pinned', 'New', 'Old'],
        );
        server.notes.removeWhere((n) => n['title'] == 'Old');
        await s.refresh(silent: true);
        expect(s.notes.length, 2);

        // an older server without /notes keeps the saved copy
        server.serverDown = true;
        server.offline = false;
        final before = s.notes.length;
        try {
          await s.refresh(silent: true);
        } catch (_) {}
        expect(s.notes.length, before);
      });
    });
  });

  // ---------------------------------------------------------------- UI
  group('screens', () {
    late FakeServer server;
    final originalSpeech = speechServiceFactory;
    final originalShare = links.shareText;

    setUp(() {
      server = FakeServer();
      appLang.value = AppLang.en;
    });
    tearDown(() {
      speechServiceFactory = originalSpeech;
      links.shareText = originalShare;
      notesClock = DateTime.now;
      appLang.value = AppLang.en;
    });

    Future<void> boot(
      WidgetTester tester, {
      double width = 412,
      bool bangla = false,
    }) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        if (bangla) 'uiLang': 'bn',
      });
      await appState.loadSettings();
      addTearDown(() {
        appState.stopTicker();
        appState.resetForTest();
        tester.view.reset();
      });
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
    }

    Future<void> openList(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('open-notes')));
      await settle(tester);
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byType(BackButton));
      await settle(tester);
    }

    Future<void> menu(WidgetTester tester, String item) async {
      await tester.tap(find.byKey(const ValueKey('note-menu')));
      await settle(tester, 400);
      await tester.tap(find.byKey(ValueKey('note-menu-$item')));
      await settle(tester, 400);
    }

    String cardId(String title) =>
        server.notes.firstWhere((n) => n['title'] == title)['id'] as String;

    testWidgets(
      'Today header opens Notes; a new note is saved once it has content',
      (tester) async {
        await http.runWithClient(() async {
          await boot(tester);
          expect(find.byKey(const ValueKey('pinned-notes-card')), findsNothing);
          await openList(tester);
          expect(find.text('Notes'), findsOneWidget);
          expect(find.text('No notes yet'), findsOneWidget);
          expect(
            find.text(
              'Shopping lists, Wi‑Fi names, important numbers — jot them down',
            ),
            findsOneWidget,
          );
          expect(find.textContaining('assword'), findsNothing);

          // an empty new note is dropped on Back
          await tester.tap(find.byKey(const ValueKey('add-note')));
          await settle(tester);
          expect(find.text('Title'), findsOneWidget);
          expect(find.text('Write…'), findsOneWidget);
          await back(tester);
          expect(appState.notes, isEmpty);
          expect(server.requests.where((r) => r == 'POST /notes'), isEmpty);

          // typing creates it after the pause, once
          await tester.tap(find.byKey(const ValueKey('add-note')));
          await settle(tester);
          await tester.enterText(
            find.byKey(const ValueKey('note-title')),
            'Wi-Fi',
          );
          await tester.enterText(
            find.byKey(const ValueKey('note-body')),
            'Bari-5G',
          );
          await settle(tester, 1000);
          expect(appState.notes, isEmpty, reason: 'still typing');
          await settle(tester, 800);
          expect(appState.notes.length, 1);
          expect(server.notes.single['body'], 'Bari-5G');
          expect(find.byKey(const ValueKey('note-edited')), findsOneWidget);
          expect(find.text('Edited Just now'), findsOneWidget);
          expect(find.text('Saved'), findsOneWidget);

          // more typing updates the same note; Back saves at once
          await tester.enterText(
            find.byKey(const ValueKey('note-body')),
            'Bari-5G / router in the hall',
          );
          await back(tester);
          expect(server.notes.length, 1);
          expect(server.notes.single['body'], 'Bari-5G / router in the hall');
          expect(find.text('Wi-Fi'), findsOneWidget, reason: 'card');
        }, server.client);
      },
    );

    testWidgets('pin: sections, ordering and the Today card', (tester) async {
      notesClock = () => DateTime(2026, 12, 25, 12);
      server
        ..addNote(title: 'Old idea', updatedAt: DateTime(2026, 12, 25, 11, 30))
        ..addNote(
          title: 'Doctor',
          body: '017',
          updatedAt: DateTime(2026, 12, 25, 11, 50),
        )
        ..addNote(
          title: 'Bazar',
          items: [
            {'text': 'Rice', 'done': false},
          ],
          updatedAt: DateTime(2026, 12, 25, 11, 40),
        );
      await http.runWithClient(() async {
        await boot(tester);
        expect(find.byKey(const ValueKey('pinned-notes-card')), findsNothing);
        await openList(tester);
        // nothing pinned: one "Today" section, no "Pinned"
        expect(
          find.byKey(const ValueKey('notes-section-pinned')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('notes-section-today')),
          findsOneWidget,
        );
        expect(find.text('3 notes'), findsOneWidget);
        expect(find.text('10 min ago'), findsOneWidget);
        // newest first, filled left to right
        final doctor = tester.getTopLeft(find.text('Doctor'));
        final bazar = tester.getTopLeft(find.text('Bazar'));
        final old = tester.getTopLeft(find.text('Old idea'));
        expect(doctor.dx, lessThan(bazar.dx));
        expect(old.dy, greaterThan(doctor.dy));

        // pin the oldest
        await tester.tap(find.byKey(ValueKey('note-${cardId('Old idea')}')));
        await settle(tester);
        expect(find.byTooltip('Pin'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('note-pin')));
        await settle(tester);
        expect(find.byTooltip('Unpin'), findsOneWidget);
        await back(tester);
        expect(
          server.notes.firstWhere((n) => n['title'] == 'Old idea')['pinned'],
          isTrue,
        );
        expect(
          find.byKey(const ValueKey('notes-section-pinned')),
          findsOneWidget,
        );
        expect(find.text('3 notes · 1 pinned'), findsOneWidget);
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('notes-section-pinned')))
              .dy,
          lessThan(
            tester
                .getTopLeft(find.byKey(const ValueKey('notes-section-today')))
                .dy,
          ),
        );
        expect(
          find.byKey(ValueKey('note-pinned-${cardId('Old idea')}')),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(find.text('Old idea')).dy,
          lessThan(tester.getTopLeft(find.text('Doctor')).dy),
        );
        expect(
          [for (final n in appState.sortedNotes) n.title].first,
          'Old idea',
        );

        // Today shows it; tapping it opens the note, "All notes" opens the list
        await back(tester);
        expect(find.byKey(const ValueKey('pinned-notes-card')), findsOneWidget);
        expect(find.text('Pinned notes'), findsOneWidget);
        expect(
          find.byKey(ValueKey('pinned-note-time-${cardId('Old idea')}')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(ValueKey('pinned-note-${cardId('Old idea')}')),
        );
        await settle(tester);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('note-title')))
              .controller!
              .text,
          'Old idea',
        );
        await back(tester);
        await tester.tap(find.byKey(const ValueKey('pinned-notes-all')));
        await settle(tester);
        expect(find.byKey(const ValueKey('notes-search')), findsOneWidget);
      }, server.client);
    });

    testWidgets('search filters titles, text and items', (tester) async {
      server
        ..addNote(title: 'Wi-Fi', body: 'Bari-5G')
        ..addNote(
          title: 'Bazar',
          items: [
            {'text': 'Eggs', 'done': false},
          ],
        )
        ..addNote(title: 'Emergency', body: 'Fire service 999');
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        final search = find.byKey(const ValueKey('notes-search'));
        expect(find.text('Search notes'), findsOneWidget);
        await tester.enterText(search, 'bari');
        await settle(tester, 200);
        expect(find.text('Wi-Fi'), findsOneWidget);
        expect(find.text('Bazar'), findsNothing);
        await tester.enterText(search, 'EGGS');
        await settle(tester, 200);
        expect(find.text('Bazar'), findsOneWidget);
        expect(find.text('Wi-Fi'), findsNothing);
        await tester.enterText(search, 'nothing like this');
        await settle(tester, 200);
        expect(find.text('No notes match “nothing like this”'), findsOneWidget);
        await tester.enterText(search, '');
        await settle(tester, 200);
        expect(find.text('Emergency'), findsOneWidget);
        expect(find.text('Wi-Fi'), findsOneWidget);
      }, server.client);
    });

    testWidgets('checklist: lines become items and back; Enter adds one', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        await tester.tap(find.byKey(const ValueKey('add-note')));
        await settle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('note-title')),
          'Bazar',
        );
        await tester.enterText(
          find.byKey(const ValueKey('note-body')),
          'Rice\nEggs',
        );
        await menu(tester, 'checklist');
        expect(find.byKey(const ValueKey('note-body')), findsNothing);
        String item(int i) => tester
            .widget<TextField>(find.byKey(ValueKey('note-item-$i')))
            .controller!
            .text;
        expect(item(0), 'Rice');
        expect(item(1), 'Eggs');

        // tick one: struck through
        await tester.tap(find.byKey(const ValueKey('note-item-check-1')));
        await settle(tester, 200);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('note-item-1')))
              .style!
              .decoration,
          TextDecoration.lineThrough,
        );

        // Enter on the last item adds the next one and focuses it
        await tester.tap(find.byKey(const ValueKey('note-item-1')));
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await settle(tester, 200);
        expect(find.byKey(const ValueKey('note-item-2')), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('note-item-2')),
          'Oil',
        );
        // "Add item", then a backspace in the empty item removes it
        await tester.tap(find.byKey(const ValueKey('note-add-item')));
        await settle(tester, 200);
        expect(find.byKey(const ValueKey('note-item-3')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await settle(tester, 200);
        expect(find.byKey(const ValueKey('note-item-3')), findsNothing);

        await settle(tester, 1800);
        expect(server.notes.single['body'], '');
        expect(server.notes.single['items'], [
          {'text': 'Rice', 'done': false},
          {'text': 'Eggs', 'done': true},
          {'text': 'Oil', 'done': false},
        ]);

        // the card shows the list with ticks
        await back(tester);
        expect(find.byIcon(Icons.check_box_rounded), findsOneWidget);
        expect(
          find.byIcon(Icons.check_box_outline_blank_rounded),
          findsNWidgets(2),
        );

        // off again: items go back to lines
        await tester.tap(find.text('Bazar'));
        await settle(tester);
        await menu(tester, 'checklist');
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('note-body')))
              .controller!
              .text,
          'Rice\nEggs\nOil',
        );
        await back(tester);
        expect(server.notes.single['items'], isEmpty);
        expect(server.notes.single['body'], 'Rice\nEggs\nOil');
      }, server.client);
    });

    testWidgets('delete with undo, and an emptied note is deleted on leaving', (
      tester,
    ) async {
      server
        ..addNote(title: 'Keep me', body: 'one')
        ..addNote(title: 'Gone', body: 'two');
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);

        // delete from the menu, then Undo
        await tester.tap(find.text('Keep me'));
        await settle(tester);
        await menu(tester, 'delete');
        await settle(tester);
        expect(find.text('Note deleted'), findsOneWidget);
        expect(find.text('Keep me'), findsNothing);
        await tester.tap(find.text('Undo'));
        await settle(tester);
        await tester.pump(AppState.undoWindow);
        await settle(tester);
        expect(find.text('Keep me'), findsOneWidget);
        expect(server.notes.length, 2);

        // delete for real
        await tester.tap(find.text('Gone'));
        await settle(tester);
        await menu(tester, 'delete');
        await tester.pump(AppState.undoWindow);
        await settle(tester, 1000);
        expect(server.notes.map((n) => n['title']), ['Keep me']);

        // emptying a note and leaving deletes it (with the same Undo)
        await tester.tap(find.text('Keep me'));
        await settle(tester);
        await tester.enterText(find.byKey(const ValueKey('note-title')), '');
        await tester.enterText(find.byKey(const ValueKey('note-body')), '   ');
        await settle(tester, 1800);
        expect(
          server.notes.single['title'],
          'Keep me',
          reason: 'not saved empty',
        );
        await back(tester);
        expect(find.text('Note deleted'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await settle(tester);
        await tester.pump(AppState.undoWindow);
        await settle(tester);
        expect(find.text('Keep me'), findsOneWidget, reason: 'last saved text');
        expect(server.notes.length, 1);
      }, server.client);
    });

    testWidgets('a note never sent and then deleted sends nothing', (
      tester,
    ) async {
      await http.runWithClient(() async {
        server.offline =
            true; // first start with no connection: nothing can be sent yet
        await boot(tester);
        expect(appState.isLocalOnly, isTrue);
        final id = appState.addNote(body: 'plan');
        appState.updateNote(id, title: 'Plan');
        expect(appState.pendingChanges, 1, reason: 'one create');
        appState.deleteNoteWithUndo(appState.noteById(id)!);
        expect(appState.notes, isEmpty);
        await tester.pump(AppState.undoWindow);
        await settle(tester);
        expect(appState.pendingChanges, 0, reason: 'create and delete dropped');
        server.offline = false;
        await appState.refresh(silent: true);
        await settle(tester);
        expect(appState.isLocalOnly, isFalse);
        expect(server.requests.where((r) => r.contains('/notes/')), isEmpty);
        expect(server.requests.where((r) => r == 'POST /notes'), isEmpty);
      }, server.client);
    });

    testWidgets('a create that may have left the phone is deleted after it', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await boot(tester);
        server.loseResponse.add('POST /notes');
        final id = appState.addNote(body: 'maybe sent');
        await settle(tester, 300);
        expect(server.notes.length, 1, reason: 'it reached the server');
        expect(appState.pendingChanges, 1, reason: 'but the answer was lost');
        server.offline = true;
        appState.deleteNoteWithUndo(appState.noteById(id)!);
        await tester.pump(AppState.undoWindow);
        await settle(tester);
        server.offline = false;
        await appState.flushOutbox();
        await settle(tester);
        expect(server.notes, isEmpty, reason: '${server.requests}');
        expect(appState.pendingChanges, 0);
      }, server.client);
    });

    testWidgets('colour, share, make a task and dictation', (tester) async {
      server.addNote(title: 'Bazar', body: 'Rice');
      final fake = FakeSpeech();
      speechServiceFactory = () => fake;
      String? shared;
      links.shareText = (t) async {
        shared = t;
        return true;
      };
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        await tester.tap(find.text('Bazar'));
        await settle(tester);

        // colour
        await tester.tap(find.byKey(const ValueKey('note-color')));
        await settle(tester);
        expect(find.byKey(const ValueKey('note-color-none')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('note-color-rose')));
        await settle(tester);
        expect(appState.notes.single.color, 'rose');

        // dictation appends to the text
        await tester.tap(find.byKey(const ValueKey('note-mic')));
        await settle(tester, 200);
        expect(find.text('Listening… go ahead'), findsOneWidget);
        fake.hear('and eggs');
        await tester.pump();
        expect(find.text('and eggs'), findsOneWidget);
        fake.hear('and eggs', isFinal: true);
        await settle(tester, 200);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('note-body')))
              .controller!
              .text,
          'Rice and eggs',
        );

        // share
        await menu(tester, 'share');
        expect(shared, 'Bazar\n\nRice and eggs');

        // make a task: the task form opens with the title
        await menu(tester, 'task');
        await settle(tester);
        expect(find.widgetWithText(TextField, 'Bazar'), findsWidgets);
        expect(find.text('Save task'), findsOneWidget);
        Navigator.of(tester.element(find.text('Save task'))).pop();
        await settle(tester);
        expect(find.text('Save task'), findsNothing);
        await back(tester);
        expect(find.byKey(const ValueKey('notes-search')), findsOneWidget);
        expect(server.notes.single['color'], 'rose');
        expect(server.notes.single['body'], 'Rice and eggs');
      }, server.client);
    });

    testWidgets('no microphone permission: a helpful message, nothing added', (
      tester,
    ) async {
      final fake = FakeSpeech()..init = SpeechInit.permissionDenied;
      speechServiceFactory = () => fake;
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        await tester.tap(find.byKey(const ValueKey('add-note')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('note-mic')));
        await settle(tester, 300);
        expect(find.textContaining('Allow the microphone'), findsOneWidget);
        expect(fake.starts, 0);
        await back(tester);
        expect(appState.notes, isEmpty);
      }, server.client);
    });

    testWidgets('cards fill their column; view and sort are remembered', (
      tester,
    ) async {
      server
        ..addNote(title: 'b short', updatedAt: DateTime.now())
        ..addNote(
          title: 'A list',
          items: [
            {'text': 'Rice', 'done': true},
            {'text': 'Oil', 'done': false},
          ],
          color: 'sky',
          updatedAt: DateTime.now().subtract(const Duration(minutes: 3)),
        );
      await http.runWithClient(() async {
        await boot(tester, width: 360);
        await openList(tester);
        final id = cardId('b short');
        final w = tester.getSize(find.byKey(ValueKey('note-card-$id'))).width;
        expect(w, greaterThanOrEqualTo(360 * 0.45));
        expect(find.text('1/2'), findsOneWidget, reason: 'checklist progress');
        expect(find.text('3 min ago'), findsOneWidget);

        // list view
        expect(find.byTooltip('List'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('notes-view-toggle')));
        await settle(tester, 300);
        expect(find.byKey(ValueKey('note-row-$id')), findsOneWidget);
        expect(
          find.byKey(ValueKey('note-accent-${cardId('A list')}')),
          findsOneWidget,
        );
        expect(find.byKey(ValueKey('note-accent-$id')), findsNothing);
        expect(
          tester.getSize(find.byKey(ValueKey('note-row-$id'))).width,
          greaterThan(300),
        );

        // sort by title: one "All notes" section, A before b
        await tester.tap(find.byKey(const ValueKey('notes-sort')));
        await settle(tester, 400);
        expect(find.text('Last edited'), findsOneWidget);
        expect(find.text('Date created'), findsOneWidget);
        expect(find.text('By title'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('notes-sort-title')));
        await settle(tester, 400);
        expect(find.byKey(const ValueKey('notes-section-all')), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('A list')).dy,
          lessThan(tester.getTopLeft(find.text('b short')).dy),
        );
        final p = await SharedPreferences.getInstance();
        expect(p.getString('notes.view'), 'list');
        expect(p.getString('notes.sort'), 'title');

        // opening the screen again keeps both
        await back(tester);
        await openList(tester);
        expect(find.byKey(ValueKey('note-row-$id')), findsOneWidget);
        expect(find.byKey(const ValueKey('notes-section-all')), findsOneWidget);
      }, server.client);
    });

    testWidgets('filter chips: all, pinned, checklists', (tester) async {
      server
        ..addNote(title: 'Plain')
        ..addNote(title: 'Pinned one', pinned: true)
        ..addNote(
          title: 'List one',
          items: [
            {'text': 'x', 'done': false},
          ],
        );
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        expect(find.text('Plain'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('notes-filter-pinned')));
        await settle(tester, 300);
        expect(find.text('Pinned one'), findsOneWidget);
        expect(find.text('Plain'), findsNothing);
        expect(find.text('List one'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('notes-filter-checklists')));
        await settle(tester, 300);
        expect(find.text('List one'), findsOneWidget);
        expect(find.text('Pinned one'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('notes-filter-all')));
        await settle(tester, 300);
        expect(find.text('Plain'), findsOneWidget);
        expect(find.text('Pinned one'), findsOneWidget);
        expect(find.text('List one'), findsOneWidget);
      }, server.client);
    });

    testWidgets('long-press: pin, colour, copy, share, delete', (tester) async {
      server
        ..addNote(title: 'Wi-Fi', body: 'Bari-5G')
        ..addNote(title: 'Other', body: 'x');
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      String? shared;
      links.shareText = (t) async {
        shared = t;
        return true;
      };
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        final id = cardId('Wi-Fi');
        Future<void> action(String a) async {
          await tester.longPress(find.byKey(ValueKey('note-$id')));
          await settle(tester, 400);
          expect(find.text('Copy'), findsOneWidget);
          await tester.tap(find.byKey(ValueKey('note-action-$a')));
          await settle(tester, 400);
        }

        await action('pin');
        expect(appState.noteById(id)!.pinned, isTrue);
        expect(
          find.byKey(const ValueKey('notes-section-pinned')),
          findsOneWidget,
        );

        await action('color');
        await tester.tap(find.byKey(const ValueKey('note-color-amber')));
        await settle(tester, 400);
        expect(appState.noteById(id)!.color, 'amber');

        await action('copy');
        expect(copied, 'Wi-Fi\n\nBari-5G');
        expect(find.text('Copied'), findsOneWidget);

        await action('share');
        expect(shared, 'Wi-Fi\n\nBari-5G');

        await action('delete');
        await settle(tester);
        expect(find.text('Note deleted'), findsOneWidget);
        expect(find.text('Wi-Fi'), findsNothing);
        await tester.tap(find.text('Undo'));
        await settle(tester);
        expect(find.text('Wi-Fi'), findsOneWidget);
        await tester.pump(AppState.undoWindow);
        await settle(tester, 1000);
        final saved = server.notes.firstWhere((n) => n['id'] == id);
        expect(saved['pinned'], isTrue);
        expect(saved['color'], 'amber');
      }, server.client);
    });

    testWidgets('quick-start templates: a title alone is not kept', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        expect(find.text('Quick start'), findsOneWidget);

        // shopping list: checklist with the title, dropped when nothing was added
        await tester.tap(find.byKey(const ValueKey('note-template-shopping')));
        await settle(tester);
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('note-title')))
              .controller!
              .text,
          'Shopping list',
        );
        expect(find.byKey(const ValueKey('note-item-0')), findsOneWidget);
        expect(find.text('New note'), findsWidgets);
        await settle(tester, 2000);
        expect(appState.notes, isEmpty);
        expect(find.byKey(const ValueKey('note-status')), findsNothing);
        await back(tester);
        expect(appState.notes, isEmpty);
        expect(find.text('No notes yet'), findsOneWidget);

        // meeting notes: kept once there is text
        await tester.tap(find.byKey(const ValueKey('note-template-meeting')));
        await settle(tester);
        expect(find.byKey(const ValueKey('note-body')), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('note-body')),
          'Budget for January',
        );
        await back(tester);
        expect(server.notes.single['title'], 'Meeting notes');
        expect(server.notes.single['body'], 'Budget for January');

        // ideas: editing the title alone also counts
        appState.deleteNoteWithUndo(appState.notes.single);
        await tester.pump(AppState.undoWindow);
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('note-template-ideas')));
        await settle(tester);
        await tester.enterText(
          find.byKey(const ValueKey('note-title')),
          'Ideas for the shop',
        );
        await back(tester);
        expect(appState.notes.single.title, 'Ideas for the shop');
      }, server.client);
    });

    testWidgets('save status, word count and the info sheet', (tester) async {
      await http.runWithClient(() async {
        await boot(tester);
        await openList(tester);
        await tester.tap(find.byKey(const ValueKey('add-note')));
        await settle(tester);
        expect(find.byKey(const ValueKey('note-status')), findsNothing);
        expect(find.text('New note'), findsWidgets);
        expect(find.text('0 words'), findsOneWidget);

        // offline: kept on the phone
        server.offline = true;
        await tester.enterText(
          find.byKey(const ValueKey('note-body')),
          'Gas line number 16496',
        );
        await tester.pump();
        expect(find.text('Saving…'), findsOneWidget);
        expect(find.text('4 words'), findsOneWidget);
        await settle(tester, 2000);
        expect(
          find.text('Saved on this phone · syncs when online'),
          findsOneWidget,
        );
        expect(find.text('Edited Just now'), findsOneWidget);

        // back online: synced
        server.offline = false;
        await appState.flushOutbox();
        await settle(tester, 300);
        expect(find.text('Saved'), findsOneWidget);
        expect(server.notes.single['body'], 'Gas line number 16496');

        // checklist count instead of words
        await tester.tap(find.byKey(const ValueKey('note-checklist-toggle')));
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('note-item-check-0')));
        await settle(tester, 300);
        expect(find.text('1/1 done'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('note-checklist-toggle')));
        await settle(tester, 300);

        // info
        final saved = appState.notes.single;
        await tester.tap(find.byKey(const ValueKey('note-menu')));
        await settle(tester, 400);
        await tester.tap(find.byKey(const ValueKey('note-menu-info')));
        await settle(tester, 600);
        expect(find.text('Note info'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('note-info-created')))
              .data,
          noteFullTime(saved.createdAt),
        );
        expect(find.byKey(const ValueKey('note-info-edited')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('note-info-words')))
              .data,
          '4',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('note-info-chars')))
              .data,
          '21',
        );
        expect(find.byKey(const ValueKey('note-info-checklist')), findsNothing);
        Navigator.of(tester.element(find.text('Note info'))).pop();
        await settle(tester);
        await back(tester);
      }, server.client);
    });

    for (final width in [320.0, 412.0]) {
      testWidgets('Bangla at ${width.round()}dp has no overflow', (
        tester,
      ) async {
        server
          ..addNote(
            title: 'খুব লম্বা একটা শিরোনাম যেটা দুই লাইনের বেশি হয়ে যেতে পারে সহজেই',
            body: List.filled(12, 'বাজারের লিস্ট').join('\n'),
            pinned: true,
            color: 'navy',
          )
          ..addNote(
            title: 'বাজার',
            items: [
              for (var i = 0; i < 7; i++) {'text': 'আইটেম $i', 'done': i.isOdd},
            ],
          );
        await http.runWithClient(() async {
          await boot(tester, width: width, bangla: true);
          expect(find.byTooltip('নোট'), findsOneWidget);
          expect(find.text('পিন করা নোট'), findsOneWidget);
          expect(find.text('সব নোট'), findsOneWidget);
          await openList(tester);
          expect(
            find.text('পিন করা'),
            findsNWidgets(2),
            reason: 'chip + section',
          );
          expect(find.text('২টি নোট · ১টি পিন করা'), findsOneWidget);
          expect(find.text('নোট খুঁজুন'), findsOneWidget);
          expect(find.text('নতুন নোট'), findsOneWidget);
          expect(find.text('+২ আরও'), findsOneWidget);
          expect(find.text('৩/৭'), findsOneWidget, reason: 'progress pill');
          expect(find.text('এইমাত্র'), findsNWidgets(2));
          await tester.tap(find.byKey(const ValueKey('notes-view-toggle')));
          await settle(tester, 300);
          expect(find.byTooltip('গ্রিড'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('বাজার'));
          await settle(tester);
          expect(find.text('সম্পাদিত এইমাত্র'), findsOneWidget);
          expect(find.text('সেভ হয়েছে'), findsOneWidget);
          expect(find.text('৩/৭ সম্পন্ন'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('note-menu')));
          await settle(tester, 400);
          for (final s in [
            'চেকলিস্ট',
            'কাজ বানান',
            'কপি করুন',
            'শেয়ার',
            'নোটের তথ্য',
            'নোট মুছুন',
          ]) {
            expect(find.text(s), findsOneWidget);
          }
          await tester.tapAt(const Offset(5, 5));
          await settle(tester, 400);
          expect(find.text('আইটেম যোগ করুন'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await back(tester);
        }, server.client);
      });
    }
  });
}
