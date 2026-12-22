import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import 'app_dialog.dart';

/// Hides the keyboard without moving focus back to a text field later (after a dropdown / picker closes, or
/// after a failed save).
void dropFocus() => FocusManager.instance.primaryFocus?.unfocus();

/// Wraps the body of a form bottom sheet: when the user has typed something and leaves by Back, a tap on the
/// barrier or a swipe down, it asks "লেখা ফেলে দেবেন?" first. Saving (which pops the route directly) is not
/// asked about.
///
/// The sheet must be opened with `showDragHandle: false`: this widget draws the handle itself, so a swipe on the
/// handle is also caught. Without typed text the sheet's own drag-to-close works as before.
class DraftGuard extends StatefulWidget {
  const DraftGuard({super.key, required this.fields, required this.child});

  /// The text fields whose change from their starting text counts as "typed something".
  final List<TextEditingController> fields;
  final Widget child;

  @override
  State<DraftGuard> createState() => _DraftGuardState();
}

class _DraftGuardState extends State<DraftGuard> {
  late final List<String> _initial = [
    for (final f in widget.fields) f.text.trim(),
  ];
  late final Listenable _changes = Listenable.merge(widget.fields);
  double _drag = 0;
  bool _asking = false;

  bool get _dirty {
    for (var i = 0; i < widget.fields.length; i++) {
      if (widget.fields[i].text.trim() != _initial[i]) return true;
    }
    return false;
  }

  Future<void> _confirm() async {
    if (_asking) return;
    _asking = true;
    dropFocus();
    HapticFeedback.lightImpact();
    final discard = await showConfirmDialog(
      context,
      title: tr('Discard what you typed?', 'লেখা ফেলে দেবেন?'),
      confirmLabel: tr('Discard', 'ফেলে দিন'),
      cancelLabel: tr('Keep editing', 'লেখা চালিয়ে যান'),
      tone: AppDialogTone.warning,
      icon: Icons.edit_off_rounded,
    );
    _asking = false;
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final handleColor = Theme.of(context).colorScheme.onSurfaceVariant
        .withValues(alpha: 0.4);
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, child) {
        final dirty = _dirty;
        return PopScope(
          canPop: !dirty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirm();
          },
          child: GestureDetector(
            key: const ValueKey('draft-guard-drag'),
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: dirty ? (_) => _drag = 0 : null,
            onVerticalDragUpdate: dirty ? (d) => _drag += d.delta.dy : null,
            onVerticalDragEnd: dirty
                ? (d) {
                    if (_drag > 56 || (d.primaryVelocity ?? 0) > 700) {
                      _confirm();
                    }
                  }
                : null,
            child: child,
          ),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: Center(
              child: Container(
                key: const ValueKey('sheet-handle'),
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          Flexible(child: widget.child),
        ],
      ),
    );
  }
}
