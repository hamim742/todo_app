import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/note.dart';
import 'package:app/services/app_links.dart' as links;
import 'package:app/services/speech_service.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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
          expect(find.textContaining('Edited Today'), findsOneWidget);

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
      server
        ..addNote(title: 'Old idea', updatedAt: DateTime(2026, 12, 1))
        ..addNote(
          title: 'Doctor',
          body: '017',
          updatedAt: DateTime(2026, 12, 3),
        )
        ..addNote(
          title: 'Bazar',
          items: [
            {'text': 'Rice', 'done': false},
          ],
          updatedAt: DateTime(2026, 12, 2),
        );
      await http.runWithClient(() async {
        await boot(tester);
        expect(find.byKey(const ValueKey('pinned-notes-card')), findsNothing);
        await openList(tester);
        // nothing pinned: no section labels
        expect(find.byKey(const ValueKey('notes-pinned-label')), findsNothing);
        expect(find.byKey(const ValueKey('notes-others-label')), findsNothing);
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
          find.byKey(const ValueKey('notes-pinned-label')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notes-others-label')),
          findsOneWidget,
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
        expect(find.text('No notes found'), findsOneWidget);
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
          expect(find.text('পিন করা'), findsOneWidget);
          expect(find.text('অন্যান্য'), findsOneWidget);
          expect(find.text('নোট খুঁজুন'), findsOneWidget);
          expect(find.text('নতুন নোট'), findsOneWidget);
          expect(find.text('আরও ২টি'), findsOneWidget);
          await tester.tap(find.text('বাজার'));
          await settle(tester);
          expect(find.textContaining('সম্পাদিত: আজ'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('note-menu')));
          await settle(tester, 400);
          for (final s in ['চেকলিস্ট', 'কাজ বানান', 'শেয়ার', 'নোট মুছুন']) {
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
