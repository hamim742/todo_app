import 'package:app/l10n/lang.dart';
import 'package:app/theme.dart';
import 'package:app/widgets/code_entry.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => appLang.value = AppLang.en);

  test('extractCode handles typing, pasting and Bangla digits', () {
    expect(extractCode('123456'), '123456');
    expect(extractCode('123 456'), '123456');
    expect(extractCode('123-456'), '123456');
    expect(extractCode('১২৩৪৫৬'), '123456');
    expect(extractCode('Your code is 123 456, valid for 10 min'), '123456');
    expect(extractCode('Code for 2026: 654321'), '654321');
    expect(extractCode('98ab76543210'), '987654');
    expect(extractCode('12'), '12');
    expect(extractCode('abc'), '');
  });

  Future<TextEditingController> show(
    WidgetTester tester, {
    double width = 360,
    String? error,
    ValueChanged<String>? onChanged,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = TextEditingController();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: CodeField(controller: c, error: error, onChanged: onChanged),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));
    return c;
  }

  Finder box(int i) => find.byKey(ValueKey('code-box-$i'));

  testWidgets('six separate boxes; the code lands one digit per box', (
    tester,
  ) async {
    final c = await show(tester);
    for (var i = 0; i < 6; i++) {
      expect(box(i), findsOneWidget);
    }
    await tester.enterText(find.byKey(const ValueKey('code-field')), '4821');
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.text, '4821');
    for (final d in ['4', '8', '2', '1']) {
      expect(find.text(d), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('pasting the whole code fills all six boxes in one go', (
    tester,
  ) async {
    String? last;
    final c = await show(tester, onChanged: (v) => last = v);
    await tester.enterText(
      find.byKey(const ValueKey('code-field')),
      'Your code is 123 456, valid for 10 min',
    );
    await tester.pump(
      const Duration(milliseconds: 700),
    ); // the "complete" ripple
    expect(c.text, '123456');
    expect(last, '123456');
    for (final d in ['1', '2', '3', '4', '5', '6']) {
      expect(find.text(d), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bangla digits are accepted and shown in Bangla', (tester) async {
    appLang.value = AppLang.bn;
    final c = await show(tester);
    await tester.enterText(find.byKey(const ValueKey('code-field')), '১২৩৪৫৬');
    await tester.pump(const Duration(milliseconds: 700));
    expect(
      c.text,
      '123456',
    ); // Latin underneath, so the server gets what it expects
    expect(find.text('১'), findsOneWidget);
    expect(find.text('৬'), findsOneWidget);
  });

  testWidgets('long-press pastes from the clipboard', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, dynamic>{'text': 'OTP: 246 810'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final c = await show(tester);
    await tester.longPress(box(2));
    await tester.pump(const Duration(milliseconds: 700));
    expect(c.text, '246810');
  });

  testWidgets('a wrong code shows the message and shakes without overflow', (
    tester,
  ) async {
    appLang.value = AppLang.bn;
    for (final w in [320.0, 360.0]) {
      final c = await show(tester, width: w, error: 'কোডটি ঠিক নয়');
      await tester.enterText(
        find.byKey(const ValueKey('code-field')),
        '111111',
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('code-field-error')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(c.text, '111111');
    }
  });
}
