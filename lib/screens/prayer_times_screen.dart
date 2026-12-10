import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/ramadan.dart' show countdownLabel;
import '../widgets/settings_widgets.dart';
import 'ramadan_screen.dart' show pickDistrict;

void openPrayerTimes(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const PrayerTimesScreen()));

/// Today's prayer times for the user's district, and the switch for prayer-anchored reminders.
class PrayerTimesScreen extends StatefulWidget {
  const PrayerTimesScreen({super.key});

  @override
  State<PrayerTimesScreen> createState() => _PrayerTimesScreenState();
}

class _PrayerTimesScreenState extends State<PrayerTimesScreen> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Prayer times', 'নামাজের সময়'))),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final now = AppState.clock();
    final d = appState.ramadanDistrict;
    final today = DateTime(now.year, now.month, now.day);
    final times = prayerTimes(today, d);
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    // the next prayer today (after Isha: tomorrow's Fajr)
    Prayer? next;
    for (final p in Prayer.values) {
      if (times[p].isAfter(now)) {
        next = p;
        break;
      }
    }
    final nextAt = next != null
        ? times[next]
        : prayerTimes(today.add(const Duration(days: 1)), d)[Prayer.fajr];

    Widget row(String name, DateTime at, {bool highlight = false, Key? key}) =>
        Container(
          key: key,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: highlight
                ? AppColors.amber.withValues(alpha: 0.18)
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: highlight
                ? Border.all(color: AppColors.amber.withValues(alpha: 0.7))
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
              ),
              Text(
                timeLabel(at),
                style: TextStyle(
                  fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                  fontSize: 15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text(
            '${longDate(today)} · ${isBn ? d.bn : d.en}',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Text(
            next == null
                ? tr(
                    'Fajr tomorrow in ${countdownLabel(nextAt.difference(now))}',
                    'আগামীকাল ফজর ${countdownLabel(nextAt.difference(now))} পরে',
                  )
                : tr(
                    '${prayerName(next)} in ${countdownLabel(nextAt.difference(now))}',
                    '${prayerName(next)} ${countdownLabel(nextAt.difference(now))} পরে',
                  ),
            key: const ValueKey('next-prayer'),
            style: TextStyle(
              color: AppColors.warn(b),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final p in Prayer.values) ...[
          row(
            prayerName(p),
            times[p],
            highlight: p == next,
            key: ValueKey('prayer-${p.name}'),
          ),
          if (p == Prayer.fajr) row(tr('Sunrise', 'সূর্যোদয়'), times.sunrise),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: Text(
            tr(
              'Start of each prayer, calculated on your phone with the Islamic Foundation Bangladesh method (Hanafi Asr). Your local mosque may differ by a few minutes.',
              'প্রতিটি ওয়াক্ত শুরুর সময়, ইসলামিক ফাউন্ডেশন বাংলাদেশের পদ্ধতিতে (আসর হানাফি) ফোনেই হিসাব করা। আপনার এলাকার মসজিদের সাথে কয়েক মিনিট এদিক-ওদিক হতে পারে।',
            ),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SettingsGroup(
            caption: tr('Settings', 'সেটিংস'),
            children: [
              SettingsRow(
                key: const ValueKey('prayer-district'),
                icon: Icons.place_rounded,
                title: tr('District', 'জেলা'),
                color: AppColors.today(b),
                value: isBn ? d.bn : d.en,
                onTap: () => pickDistrict(context),
              ),
              SettingsRow(
                key: const ValueKey('prayer-toggle'),
                icon: Icons.mosque_rounded,
                title: tr(
                  'Reminders by prayer time',
                  'নামাজের সময় ধরে রিমাইন্ডার',
                ),
                subtitle: tr(
                  'Shows “By prayer time” in the task form',
                  'কাজের ফর্মে “নামাজ ধরে” দেখাবে',
                ),
                color: AppColors.tomorrow(b),
                showChevron: false,
                trailing: Switch(
                  value: appState.prayerTimesEnabled,
                  onChanged: appState.setPrayerTimesEnabled,
                ),
                onTap: () => appState.setPrayerTimesEnabled(
                  !appState.prayerTimesEnabled,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          child: Text(
            tr(
              'Say or type it: “after Asr call mom”, “before Maghrib buy bread”, “after Jumu’ah haircut”. Before = 30 min before the prayer starts; After = 30 min after (Maghrib 20). The time moves with the prayer every day.',
              'বলুন বা লিখুন: “আসরের পরে মাকে ফোন”, “মাগরিবের আগে বাজার”, “জুমার পরে চুল কাটা”। আগে = ওয়াক্ত শুরুর ৩০ মিনিট আগে, পরে = ৩০ মিনিট পরে (মাগরিবে ২০)। সময়টা প্রতিদিন নামাজের সাথে মিলিয়ে বদলায়।',
            ),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
