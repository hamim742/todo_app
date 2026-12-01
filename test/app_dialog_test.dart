import 'dart:async';
import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/screens/settings_view.dart' show showGoogleSetupDialog;
import 'package:app/theme.dart';
import 'package:app/widgets/app_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// A tiny host app with an "open" button; [open] receives the context and its result is stored in [result].
class DialogHost {
  Object? result = 'unset';
}

Future<DialogHost> pumpHost(
  WidgetTester tester,
  Future<Object?> Function(BuildContext) open, {
  Brightness brightness = Brightness.light,
  Size size = const Size(400, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final host = DialogHost();
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(brightness),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async => host.result = await open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await settle(tester);
  return host;
}

ColorScheme schemeOf(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(AppDialog))).colorScheme;

Color confirmBg(WidgetTester tester) => tester
    .widget<FilledButton>(find.byType(FilledButton))
    .style!
    .backgroundColor!
    .resolve(<WidgetState>{})!;

Color tileColor(WidgetTester tester) =>
    (tester
                .widget<Container>(
                  find.byKey(const ValueKey('dialog-icon-tile')),
                )
                .decoration!
            as BoxDecoration)
        .color!;

void main() {
  group('showConfirmDialog', () {
    testWidgets('shows icon tile, title, message and two equal-width buttons', (
      tester,
    ) async {
      await pumpHost(
        tester,
        (c) => showConfirmDialog(
          c,
          title: 'Sign out?',
          message: 'Your tasks stay safe.',
          confirmLabel: 'Sign out',
          icon: Icons.logout_rounded,
        ),
      );
      expect(find.text('Sign out?'), findsOneWidget);
      expect(find.text('Your tasks stay safe.'), findsOneWidget);
      expect(find.byKey(const ValueKey('dialog-icon-tile')), findsOneWidget);
      final cancel = tester.getSize(find.byType(OutlinedButton));
      final confirm = tester.getSize(find.byType(FilledButton));
      expect(cancel.width, closeTo(confirm.width, 0.5), reason: 'equal widths');
      expect(
        tester.getTopLeft(find.byType(OutlinedButton)).dy,
        tester.getTopLeft(find.byType(FilledButton)).dy,
        reason: 'side by side',
      );
      expect(
        tester.getTopLeft(find.byType(OutlinedButton)).dx,
        lessThan(tester.getTopLeft(find.byType(FilledButton)).dx),
        reason: 'Cancel on the left',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('card is rounded 28', (tester) async {
      await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'T', message: 'm'),
      );
      final shape =
          tester.widget<Dialog>(find.byType(Dialog)).shape!
              as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(28));
    });

    testWidgets('confirm returns true and closes', (tester) async {
      final host = await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'Sure?', confirmLabel: 'Yes'),
      );
      await tester.tap(find.text('Yes'));
      await settle(tester);
      expect(host.result, true);
      expect(find.text('Sure?'), findsNothing);
    });

    testWidgets('cancel returns false and closes', (tester) async {
      final host = await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'Sure?', confirmLabel: 'Yes'),
      );
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(host.result, false);
      expect(find.text('Sure?'), findsNothing);
    });

    testWidgets('tapping the barrier dismisses with null', (tester) async {
      final host = await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'Sure?'),
      );
      await tester.tapAt(const Offset(8, 8));
      await settle(tester);
      expect(host.result, isNull);
      expect(find.text('Sure?'), findsNothing);
    });

    testWidgets('barrierDismissible: false keeps it open', (tester) async {
      await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'Sure?', barrierDismissible: false),
      );
      await tester.tapAt(const Offset(8, 8));
      await settle(tester);
      expect(find.text('Sure?'), findsOneWidget);
    });

    testWidgets(
      'while onConfirm runs: spinner, both buttons disabled, barrier does not dismiss; then closes with true',
      (tester) async {
        final done = Completer<String?>();
        final host = await pumpHost(
          tester,
          (c) => showConfirmDialog(
            c,
            title: 'Delete?',
            confirmLabel: 'Delete',
            onConfirm: () => done.future,
          ),
        );
        await tester.tap(find.text('Delete'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(
          const Duration(milliseconds: 200),
        ); // AnimatedSwitcher drops the old label one frame after its fade

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          find.text('Delete'),
          findsNothing,
          reason: 'label replaced by the spinner',
        );
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        expect(
          tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
          isNull,
        );

        await tester.tapAt(const Offset(8, 8)); // barrier
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Delete?'),
          findsOneWidget,
          reason: 'cannot be dismissed mid-request',
        );

        done.complete(null);
        await settle(tester);
        expect(host.result, true);
        expect(find.text('Delete?'), findsNothing);
      },
    );

    testWidgets(
      'onConfirm error is shown inline, the dialog stays and buttons come back',
      (tester) async {
        final host = await pumpHost(
          tester,
          (c) => showConfirmDialog(
            c,
            title: 'Delete?',
            confirmLabel: 'Delete',
            onConfirm: () async => 'Could not delete',
          ),
        );
        await tester.tap(find.text('Delete'));
        await settle(tester);
        expect(find.text('Could not delete'), findsOneWidget);
        expect(find.text('Delete?'), findsOneWidget);
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNotNull,
        );
        expect(host.result, 'unset');
      },
    );

    testWidgets(
      'onConfirm that throws shows a generic message instead of crashing',
      (tester) async {
        await pumpHost(
          tester,
          (c) => showConfirmDialog(
            c,
            title: 'Delete?',
            confirmLabel: 'Delete',
            onConfirm: () async => throw StateError('x'),
          ),
        );
        await tester.tap(find.text('Delete'));
        await settle(tester);
        expect(find.textContaining('Something went wrong'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    for (final b in Brightness.values) {
      testWidgets(
        'tones: danger = rose/red button + red tile, primary = theme blue (${b.name})',
        (tester) async {
          await pumpHost(
            tester,
            (c) => showConfirmDialog(
              c,
              title: 'Danger',
              tone: AppDialogTone.danger,
              icon: Icons.delete_outline_rounded,
            ),
            brightness: b,
          );
          final s = schemeOf(tester);
          expect(confirmBg(tester), s.error);
          expect(tileColor(tester), s.errorContainer);
        },
      );

      testWidgets('primary tone uses the brand colour (${b.name})', (
        tester,
      ) async {
        await pumpHost(
          tester,
          (c) =>
              showConfirmDialog(c, title: 'Plain', icon: Icons.logout_rounded),
          brightness: b,
        );
        final s = schemeOf(tester);
        expect(confirmBg(tester), s.primary);
        expect(
          s.primary,
          b == Brightness.dark ? AppColors.sky : AppColors.blue,
        );
        expect(tileColor(tester), s.primaryContainer);
      });
    }

    testWidgets('narrow card stacks the buttons (confirm above cancel)', (
      tester,
    ) async {
      await pumpHost(
        tester,
        (c) => showConfirmDialog(c, title: 'Narrow', confirmLabel: 'OK now'),
        size: const Size(300, 700),
      );
      expect(
        tester.getTopLeft(find.byType(FilledButton)).dy,
        lessThan(tester.getTopLeft(find.byType(OutlinedButton)).dy),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('showInfoDialog / Google setup', () {
    testWidgets('one full-width button closes it', (tester) async {
      await pumpHost(
        tester,
        (c) => showInfoDialog(
          c,
          title: 'Heads up',
          message: 'Nothing here yet',
          buttonLabel: 'Got it',
        ),
      );
      expect(find.text('Heads up'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      await tester.tap(find.text('Got it'));
      await settle(tester);
      expect(find.text('Heads up'), findsNothing);
    });

    testWidgets(
      'long content scrolls while the action button stays pinned on screen (short phone)',
      (tester) async {
        await pumpHost(
          tester,
          (c) => showGoogleSetupDialog(c),
          size: const Size(360, 520),
        );
        final button = tester.getRect(
          find.widgetWithText(FilledButton, 'Got it'),
        );
        expect(
          button.bottom,
          lessThanOrEqualTo(520),
          reason: 'button is not pushed below the fold',
        );
        expect(button.top, greaterThan(0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Google setup dialog lists the three Firebase steps', (
      tester,
    ) async {
      await pumpHost(tester, (c) => showGoogleSetupDialog(c));
      expect(find.text('Google sign-in needs setup'), findsOneWidget);
      expect(find.byType(AppDialogStep), findsNWidgets(3));
      expect(find.textContaining('Authentication'), findsOneWidget);
      expect(find.textContaining('FIREBASE_API_KEY'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Got it'));
      await settle(tester);
      expect(find.text('Google sign-in needs setup'), findsNothing);
    });
  });

  group('AppFormDialog', () {
    Future<DialogHost> openForm(
      WidgetTester tester, {
      Future<String?> Function(TextEditingController)? onSubmit,
      String? Function(TextEditingController)? validate,
      bool Function(TextEditingController)? canSubmit,
      void Function(TextEditingController)? onDispose,
    }) {
      return pumpHost(
        tester,
        (c) => showAppDialog<bool>(
          c,
          builder: (_) => AppFormDialog<TextEditingController>(
            title: 'Rename',
            confirmLabel: 'Save',
            create: TextEditingController.new,
            dispose: (f) {
              onDispose?.call(f);
              f.dispose();
            },
            validate: validate,
            canSubmit: canSubmit,
            builder: (context, f, scope) => TextField(
              controller: f,
              enabled: !scope.busy,
              onChanged: (_) => scope.rebuild(),
              onSubmitted: (_) => scope.submit(),
            ),
            onSubmit: onSubmit ?? (f) async => null,
          ),
        ),
      );
    }

    testWidgets('validation message appears inline and nothing is submitted', (
      tester,
    ) async {
      var submitted = 0;
      await openForm(
        tester,
        validate: (f) => f.text.isEmpty ? 'Enter a name' : null,
        onSubmit: (f) async {
          submitted++;
          return null;
        },
      );
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text('Enter a name'), findsOneWidget);
      expect(submitted, 0);
      expect(find.text('Rename'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Sam');
      await settle(tester, 100);
      expect(
        find.text('Enter a name'),
        findsNothing,
        reason: 'typing clears the error',
      );
    });

    testWidgets(
      'submit shows a spinner, stays open until done, then pops true; controller is disposed',
      (tester) async {
        final done = Completer<String?>();
        var disposed = false;
        final host = await openForm(
          tester,
          onSubmit: (f) => done.future,
          onDispose: (_) => disposed = true,
        );
        await tester.enterText(find.byType(TextField), 'Sam');
        await tester.tap(find.text('Save'));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).enabled,
          isFalse,
          reason: 'fields lock while saving',
        );
        expect(
          tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull,
        );
        expect(disposed, isFalse);

        done.complete(null);
        await settle(tester);
        expect(host.result, true);
        expect(find.text('Rename'), findsNothing);
        expect(disposed, isTrue);
      },
    );

    testWidgets('server error stays inline, dialog open, button usable again', (
      tester,
    ) async {
      final host = await openForm(
        tester,
        onSubmit: (f) async => 'Name already taken',
      );
      await tester.enterText(find.byType(TextField), 'Sam');
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text('Name already taken'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(host.result, 'unset');
    });

    testWidgets('canSubmit keeps the button disabled until satisfied', (
      tester,
    ) async {
      await openForm(tester, canSubmit: (f) => f.text == 'DELETE');
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'delete');
      await settle(tester, 100);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), 'DELETE');
      await settle(tester, 100);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('pressing "done" on the keyboard submits', (tester) async {
      final host = await openForm(tester);
      await tester.enterText(find.byType(TextField), 'Sam');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(host.result, true);
    });

    testWidgets('Cancel pops false', (tester) async {
      final host = await openForm(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(host.result, false);
    });

    testWidgets(
      'scrolls instead of overflowing with the on-screen keyboard open',
      (tester) async {
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        addTearDown(tester.view.resetViewInsets);
        await openForm(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(SingleChildScrollView), findsWidgets);
      },
    );
  });

  group('Settings uses the dialogs', () {
    final account = {
      'id': 'u1',
      'name': 'Hamim',
      'email': 'me@example.com',
      'provider': 'password',
    };

    void setup(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      addTearDown(() {
        appState.resetForTest();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        'token': 'account-token',
        'user': jsonEncode(account),
      });
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.text('Settings').last);
      await settle(tester, 1200);
    }

    testWidgets(
      'Sign out: dismissing or cancelling keeps the account; confirming signs out',
      (tester) async {
        setup(tester);
        final server = FakeServer()..user = account;
        await http.runWithClient(() async {
          await openSettings(tester);
          await tester.tap(find.text('Sign out'));
          await settle(tester, 700);
          expect(find.text('Sign out?'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('dialog-icon-tile')),
            findsOneWidget,
          );

          await tester.tapAt(const Offset(6, 6)); // barrier
          await settle(tester, 700);
          expect(find.text('Sign out?'), findsNothing);
          expect(appState.isGuest, isFalse);

          await tester.tap(find.text('Sign out'));
          await settle(tester, 700);
          await tester.tap(find.text('Cancel'));
          await settle(tester, 700);
          expect(appState.isGuest, isFalse);

          await tester.tap(find.text('Sign out'));
          await settle(tester, 700);
          await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
          await settle(tester, 2500);
          expect(appState.isGuest, isTrue);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'Change name: saves through the dialog and confirms with a toast',
      (tester) async {
        setup(tester);
        final server = FakeServer()..user = account;
        await http.runWithClient(() async {
          await openSettings(tester);
          await tester.tap(find.text('Change name'));
          await settle(tester, 700);
          expect(
            find.text('Change name'),
            findsNWidgets(2),
            reason: 'row + dialog title',
          );
          await tester.enterText(find.byType(TextField), '');
          await tester.tap(find.text('Save'));
          await settle(tester, 400);
          expect(find.text('Enter a name'), findsOneWidget);

          await tester.enterText(find.byType(TextField), 'Hamim Khan');
          await tester.tap(find.text('Save'));
          await settle(tester, 1800);
          expect(find.text('Name updated'), findsOneWidget);
          expect(appState.user?.name, 'Hamim Khan');
          expect(find.byType(AppDialog), findsNothing);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'Change password: short password is rejected inline, then it succeeds',
      (tester) async {
        setup(tester);
        final server = FakeServer()..user = account;
        await http.runWithClient(() async {
          await openSettings(tester);
          await tester.tap(find.text('Change password'));
          await settle(tester, 700);
          await tester.enterText(find.byType(TextField).first, 'secret12');
          await tester.enterText(find.byType(TextField).last, '123');
          await tester.tap(find.text('Change'));
          await settle(tester, 400);
          expect(find.textContaining('6+ characters'), findsOneWidget);

          await tester.enterText(find.byType(TextField).last, 'newpass12');
          await tester.tap(find.text('Change'));
          await settle(tester, 1800);
          expect(find.text('Password changed'), findsOneWidget);
          expect(find.byType(AppDialog), findsNothing);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );
  });
}
