import 'dart:async';

import 'package:flutter/services.dart'
    show HapticFeedback, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/device_platform.dart';
import '../services/notification_service.dart';
import '../services/snooze.dart';
import '../theme.dart';
import '../utils/dates.dart';

/// Night-sky background; white text and amber accents read well on it.
const _night = LinearGradient(
  colors: [Color(0xFF07122A), AppColors.navy],
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
);

bool _open = false;

/// Puts the clock-style alarm screen on top of everything (once; a second alarm while it is up replaces nothing).
Future<void> showFullScreenAlarm(FullScreenAlarm a) async {
  final nav = navigatorKey.currentState;
  if (nav == null || _open) return;
  _open = true;
  try {
    await nav.push(
      PageRouteBuilder<void>(
        opaque: true,
        fullscreenDialog: true,
        pageBuilder: (_, _, _) => AlarmScreen(alarm: a),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  } finally {
    _open = false;
  }
}

/// Full-screen alarm: big clock, what it is for, and Done / Snooze / Stop (Sehri: "I'm up" / ring again).
/// While it is up the app shows over the lock screen; closing it hides the app behind the lock again.
class AlarmScreen extends StatefulWidget {
  const AlarmScreen({super.key, required this.alarm});
  final FullScreenAlarm alarm;

  @override
  State<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends State<AlarmScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);
  Timer? _clock;
  bool _closing = false;

  FullScreenAlarm get a => widget.alarm;

  @override
  void initState() {
    super.initState();
    unawaited(DevicePlatform.instance.showOverLockScreen(true));
    _clock = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _open = false;
    _clock?.cancel();
    _pulse.dispose();
    unawaited(DevicePlatform.instance.showOverLockScreen(false));
    super.dispose();
  }

  /// Stops the ringing notification and closes the screen after [action].
  Future<void> _finish([Future<void> Function()? action]) async {
    if (_closing) return;
    setState(() => _closing = true);
    HapticFeedback.mediumImpact();
    final id = a.notificationId;
    if (id != null) await NotificationService.instance.cancel(id);
    if (action != null) await action();
    // pop() — not maybePop(): the back-button guard below must not stop our own close
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _done() => _finish(() async {
    final id = a.taskId;
    if (id != null) await appState.completeFromAlarm(id);
  });

  Future<void> _snooze() {
    final minutes = appState.snoozeMinutes;
    return _finish(() async {
      if (a.isSehri) {
        await NotificationService.instance.snoozeSehri(a, minutes);
        return;
      }
      final t = appState.taskById(a.taskId!);
      if (t != null) await appState.snooze(t, minutes);
    });
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final title = a.title.replaceFirst('⏰ ', '').trim();
    final snoozeText = tr(
      'Snooze ${snoozeLabel(appState.snoozeMinutes)}',
      '${snoozeLabel(appState.snoozeMinutes)} পরে আবার',
    );

    return PopScope(
      // back = stop the sound, like "Stop"
      canPop: _closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish();
      },
      // light status-bar icons on the dark night background
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          key: const ValueKey('alarm-screen'),
          body: Container(
            decoration: const BoxDecoration(gradient: _night),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                child: Column(
                  children: [
                    const Spacer(),
                    ScaleTransition(
                      scale: Tween(begin: 0.92, end: 1.08).animate(
                        CurvedAnimation(
                          parent: _pulse,
                          curve: Curves.easeInOut,
                        ),
                      ),
                      child: Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.amber.withValues(alpha: 0.18),
                          border: Border.all(color: AppColors.amber, width: 2),
                        ),
                        child: Icon(
                          a.isSehri
                              ? Icons.nights_stay_rounded
                              : Icons.alarm_rounded,
                          color: AppColors.amber,
                          size: 48,
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    FittedBox(
                      child: Text(
                        timeLabel(now),
                        key: const ValueKey('alarm-clock'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 56,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      longDate(now),
                      style: const TextStyle(color: Color(0xB3FFFFFF)),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      title,
                      key: const ValueKey('alarm-title'),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    if (a.body.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        a.body,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const Spacer(flex: 2),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('alarm-done'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.amber,
                          foregroundColor: const Color(0xFF1F1300),
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: a.isSehri ? () => _finish() : _done,
                        icon: const Icon(Icons.check_rounded),
                        // style on the Text, not the button: a button textStyle would drop the app's Bangla font
                        label: Text(
                          a.isSehri
                              ? tr('I’m up', 'উঠেছি')
                              : tr('Done', 'হয়ে গেছে'),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        key: const ValueKey('alarm-snooze'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0x80FFFFFF)),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: _snooze,
                        icon: const Icon(Icons.snooze_rounded),
                        label: Text(snoozeText),
                      ),
                    ),
                    if (!a.isSehri) ...[
                      const SizedBox(height: 4),
                      TextButton(
                        key: const ValueKey('alarm-stop'),
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xCCFFFFFF),
                        ),
                        onPressed: () => _finish(),
                        child: Text(
                          tr('Stop the alarm', 'অ্যালার্ম বন্ধ করুন'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
