import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../l10n/lang.dart';

/// Colour family of a dialog's icon tile. Buttons are always the theme blue unless the dialog is destructive.
enum AppDialogTone { primary, danger, warning }

/// Tile colours for [tone] (same mapping as the web dialogs).
({Color bg, Color fg}) appDialogTileColors(
  ColorScheme scheme,
  AppDialogTone tone,
) {
  final dark = scheme.brightness == Brightness.dark;
  return switch (tone) {
    AppDialogTone.primary => (
      bg: scheme.primaryContainer,
      fg: scheme.onPrimaryContainer,
    ),
    AppDialogTone.danger => (
      bg: scheme.errorContainer,
      fg: dark ? scheme.error : scheme.onErrorContainer,
    ),
    AppDialogTone.warning => (
      bg: AppColors.amber.withValues(alpha: dark ? 0.2 : 0.18),
      fg: dark ? AppColors.amber : const Color(0xFF92400E),
    ),
  };
}

String get _generic => tr(
  'Something went wrong. Please try again.',
  'কিছু একটা সমস্যা হয়েছে। আবার চেষ্টা করুন।',
);

/// The English default labels ('Cancel', 'Confirm', 'OK') shown in the current UI language.
String _defaultLabel(String s) => switch (s) {
  'Cancel' => tr('Cancel', 'বাতিল'),
  'Confirm' => tr('Confirm', 'নিশ্চিত করুন'),
  'OK' => tr('OK', 'ঠিক আছে'),
  _ => s,
};

/// Opens [builder] (normally an [AppDialog]) with the app's dialog motion: the card scales 0.94 → 1 while it fades
/// in (~220 ms, easeOutCubic) over a softly dimmed + blurred barrier. Tapping the barrier / back dismisses it
/// unless [barrierDismissible] is false (an [AppDialog] with `canPop: false` also blocks it while busy).
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: tr('Dismiss', 'বন্ধ করুন'),
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, _) => Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: builder(ctx),
    ),
    transitionBuilder: (ctx, animation, _, child) {
      final t = animation.drive(CurveTween(curve: Curves.easeOutCubic));
      return AnimatedBuilder(
        animation: t,
        child: child,
        builder: (context, child) => BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 3 * t.value, sigmaY: 3 * t.value),
          child: FadeTransition(
            opacity: t,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1).animate(t),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// The dialog card: rounded-28, icon tile, centred bold title, muted message, optional [content] (fields, steps…)
/// and an [actions] row (usually [AppDialogActions]).
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.icon,
    this.tone = AppDialogTone.primary,
    this.content,
    this.actions,
    this.canPop = true,
    this.maxWidth = 400,
  });

  final String title;
  final String? message;
  final IconData? icon;
  final AppDialogTone tone;
  final Widget? content;
  final Widget? actions;

  /// false while a request is running: blocks barrier-tap and back so the dialog can't vanish mid-action.
  final bool canPop;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tile = appDialogTileColors(scheme, tone);
    return PopScope(
      canPop: canPop,
      child: Dialog(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black,
        elevation: 12,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          // Header + content scroll (long steps, forms with the keyboard open); the buttons stay pinned below.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (icon != null) ...[
                        Center(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.7, end: 1),
                            duration: const Duration(milliseconds: 380),
                            curve: Curves.easeOutBack,
                            builder: (context, v, child) =>
                                Transform.scale(scale: v, child: child),
                            child: Container(
                              key: const ValueKey('dialog-icon-tile'),
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: tile.bg,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Icon(icon, size: 28, color: tile.fg),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Semantics(
                        header: true,
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                        ),
                      ),
                      if (message != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            height: 1.45,
                            fontSize: 14.5,
                          ),
                        ),
                      ],
                      if (content != null) ...[
                        const SizedBox(height: 18),
                        content!,
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  actions == null ? 0 : 22,
                  24,
                  24,
                ),
                child: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two equal-width buttons — outlined "Cancel" + filled confirm (blue, or rose when [destructive]).
/// They stack on very narrow cards. While [busy] the confirm button shows a spinner and both are disabled.
/// A null [cancelLabel] gives a single full-width confirm button (info dialogs).
class AppDialogActions extends StatelessWidget {
  const AppDialogActions({
    super.key,
    required this.confirmLabel,
    required this.onConfirm,
    this.cancelLabel = 'Cancel',
    this.onCancel,
    this.busy = false,
    this.destructive = false,
  });

  final String confirmLabel;
  final String? cancelLabel;

  /// null disables the confirm button (e.g. a form that isn't valid yet).
  final VoidCallback? onConfirm;
  final VoidCallback? onCancel;
  final bool busy;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = destructive ? scheme.error : scheme.primary;
    final fg = destructive ? scheme.onError : scheme.onPrimary;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    const size = Size.fromHeight(50);

    final confirm = FilledButton(
      onPressed: busy ? null : onConfirm,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        // keep the coloured look while the spinner runs
        disabledBackgroundColor: busy ? bg : null,
        disabledForegroundColor: busy ? fg : null,
        minimumSize: size,
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: kAppFont,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: busy
            ? SizedBox(
                key: const ValueKey('busy'),
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
              )
            : Text(
                _defaultLabel(confirmLabel),
                key: const ValueKey('label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
      ),
    );

    if (cancelLabel == null) return confirm;

    final cancel = OutlinedButton(
      onPressed: busy
          ? null
          : (onCancel ?? () => Navigator.pop(context, false)),
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outlineVariant),
        minimumSize: size,
        shape: shape,
        textStyle: const TextStyle(
          fontFamily: kAppFont,
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
      child: Text(
        _defaultLabel(cancelLabel!),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < 280
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [confirm, const SizedBox(height: 10), cancel],
            )
          : Row(
              children: [
                Expanded(child: cancel),
                const SizedBox(width: 12),
                Expanded(child: confirm),
              ],
            ),
    );
  }
}

/// Inline error box shown inside a dialog (used by confirm + form dialogs).
class AppDialogError extends StatelessWidget {
  const AppDialogError(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Container(
              key: const ValueKey('dialog-error'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: scheme.onErrorContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      message!,
                      style: TextStyle(
                        color: scheme.onErrorContainer,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

// ------------------------------------------------------------------------------------------ confirm

/// A confirm dialog. Returns `true` when confirmed (after [onConfirm] succeeded), `false` on Cancel, and `null`
/// when dismissed by tapping the barrier / back.
///
/// [onConfirm] is optional: when given, the dialog stays open with a spinner on the confirm button until it
/// completes. It returns an error message (shown inline, dialog stays open) or null on success.
Future<bool?> showConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  AppDialogTone tone = AppDialogTone.primary,
  IconData? icon,
  Future<String?> Function()? onConfirm,
  bool barrierDismissible = true,
}) {
  return showAppDialog<bool>(
    context,
    barrierDismissible: barrierDismissible,
    builder: (_) => _ConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      tone: tone,
      icon: icon,
      onConfirm: onConfirm,
    ),
  );
}

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.tone,
    required this.icon,
    required this.onConfirm,
  });

  final String title, confirmLabel, cancelLabel;
  final String? message;
  final AppDialogTone tone;
  final IconData? icon;
  final Future<String?> Function()? onConfirm;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    HapticFeedback.lightImpact();
    final run = widget.onConfirm;
    if (run == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? err;
    try {
      err = await run();
    } catch (_) {
      err = _generic;
    }
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: widget.title,
      message: widget.message,
      icon: widget.icon,
      tone: widget.tone,
      canPop: !_busy,
      content: _error == null ? null : AppDialogError(_error),
      actions: AppDialogActions(
        confirmLabel: widget.confirmLabel,
        cancelLabel: widget.cancelLabel,
        busy: _busy,
        destructive: widget.tone == AppDialogTone.danger,
        onConfirm: _confirm,
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ info

/// A one-button information dialog (e.g. "Google sign-in needs setup", "Not on the store yet").
Future<void> showInfoDialog(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  IconData icon = Icons.info_outline_rounded,
  AppDialogTone tone = AppDialogTone.warning,
  String buttonLabel = 'OK',
}) {
  return showAppDialog<void>(
    context,
    builder: (ctx) => AppDialog(
      title: title,
      message: message,
      icon: icon,
      tone: tone,
      content: content,
      actions: AppDialogActions(
        confirmLabel: buttonLabel,
        cancelLabel: null,
        onConfirm: () => Navigator.pop(ctx),
      ),
    ),
  );
}

/// A numbered step row for how-to dialogs.
class AppDialogStep extends StatelessWidget {
  const AppDialogStep({super.key, required this.number, required this.text});
  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                text,
                style: const TextStyle(height: 1.4, fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------ forms

/// Handed to an [AppFormDialog] builder so fields can trigger a rebuild, read the busy flag and submit on "enter".
class AppFormScope {
  AppFormScope._(this._state);
  final _AppFormDialogState _state;

  bool get busy => _state._busy;
  void rebuild() => _state._rebuild();
  Future<void> submit() => _state._submit();
}

/// A dialog with input fields. It owns the fields' state object `C` (typically controllers): [create] runs once and
/// [dispose] runs when the dialog closes. "Submit" validates, runs [onSubmit] with a spinner (dialog stays open),
/// shows a returned error inline, and pops `true` on success. The caller shows any success message.
class AppFormDialog<C> extends StatefulWidget {
  const AppFormDialog({
    super.key,
    required this.title,
    required this.confirmLabel,
    required this.create,
    required this.builder,
    required this.onSubmit,
    this.dispose,
    this.message,
    this.icon,
    this.tone = AppDialogTone.primary,
    this.cancelLabel = 'Cancel',
    this.validate,
    this.canSubmit,
  });

  final String title, confirmLabel, cancelLabel;
  final String? message;
  final IconData? icon;
  final AppDialogTone tone;
  final C Function() create;
  final void Function(C form)? dispose;
  final Widget Function(BuildContext context, C form, AppFormScope scope)
  builder;

  /// Returns an error message to show (and not submit), or null when the form is valid.
  final String? Function(C form)? validate;

  /// Return false to keep the confirm button disabled (e.g. until the user typed DELETE).
  final bool Function(C form)? canSubmit;

  /// Returns an error message (dialog stays open) or null on success (dialog closes with `true`).
  final Future<String?> Function(C form) onSubmit;

  @override
  State<AppFormDialog<C>> createState() => _AppFormDialogState<C>();
}

class _AppFormDialogState<C> extends State<AppFormDialog<C>> {
  late final C _form = widget.create();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    widget.dispose?.call(_form);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() => _error = null);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(widget.canSubmit?.call(_form) ?? true)) return;
    final invalid = widget.validate?.call(_form);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _busy = true;
      _error = null;
    });
    String? err;
    try {
      err = await widget.onSubmit(_form);
    } catch (_) {
      err = _generic;
    }
    if (!mounted) return;
    if (err == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.canSubmit?.call(_form) ?? true;
    return AppDialog(
      title: widget.title,
      message: widget.message,
      icon: widget.icon,
      tone: widget.tone,
      canPop: !_busy,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          widget.builder(context, _form, AppFormScope._(this)),
          AppDialogError(_error),
        ],
      ),
      actions: AppDialogActions(
        confirmLabel: widget.confirmLabel,
        cancelLabel: widget.cancelLabel,
        busy: _busy,
        destructive: widget.tone == AppDialogTone.danger,
        onConfirm: enabled ? _submit : null,
      ),
    );
  }
}
