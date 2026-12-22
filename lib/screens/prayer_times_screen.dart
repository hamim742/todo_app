import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/bangla_calendar.dart';
import '../utils/dates.dart';
import '../utils/prayer_alarms.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/ramadan.dart' show countdownLabel;
import '../widgets/easy_time_picker.dart';
import '../widgets/islamic_icons.dart';
import '../widgets/settings_widgets.dart';
import 'alarm_reliability_screen.dart';
import 'qibla_screen.dart' show openQibla;
import 'ramadan_screen.dart' show RamadanCard, openRamadan, pickDistrict;

void openPrayerTimes(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const PrayerTimesScreen()));

/// The prayer page, opened from the Ibadat tab's prayer card and from Settings.
class PrayerTimesScreen extends StatelessWidget {
  const PrayerTimesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Prayer times', 'নামাজের সময়'))),
    body: const PrayerTimesView(),
  );
}

/// Where "now" sits in the prayer day: the waqt running now (if any), the next prayer, and when each begins / ends.
class WaqtState {
  const WaqtState({
    required this.current,
    required this.currentStart,
    required this.currentEnd,
    required this.next,
    required this.nextAt,
    required this.nextIsTomorrow,
  });
  final Prayer? current;
  final DateTime? currentStart, currentEnd;
  final Prayer next;
  final DateTime nextAt;
  final bool nextIsTomorrow;

  /// Fajr → sunrise, Dhuhr → Asr, Asr → Maghrib, Maghrib → Isha, Isha → the next Fajr.
  /// The stretch between sunrise and Dhuhr belongs to no prayer.
  static WaqtState of(DateTime now, District d, PrayerCustom custom) {
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    DateTime at(DateTime day, Prayer p) => prayerStartFor(day, p, d, custom);
    final calc = prayerTimes(today, d);
    final fajr = at(today, Prayer.fajr);
    final tomorrowFajr = at(tomorrow, Prayer.fajr);

    Prayer? cur;
    DateTime? start, end;
    if (now.isBefore(fajr)) {
      cur = Prayer.isha; // still last night's Isha
      start = at(yesterday, Prayer.isha);
      end = fajr;
    } else if (now.isBefore(calc.sunrise)) {
      cur = Prayer.fajr;
      start = fajr;
      end = calc.sunrise;
    } else {
      final order = [Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha];
      for (var i = 0; i < order.length; i++) {
        final s = at(today, order[i]);
        final e = i + 1 < order.length ? at(today, order[i + 1]) : tomorrowFajr;
        if (!now.isBefore(s) && now.isBefore(e)) {
          cur = order[i];
          start = s;
          end = e;
        }
      }
    }
    for (final p in Prayer.values) {
      if (at(today, p).isAfter(now)) {
        return WaqtState(
          current: cur,
          currentStart: start,
          currentEnd: end,
          next: p,
          nextAt: at(today, p),
          nextIsTomorrow: false,
        );
      }
    }
    return WaqtState(
      current: cur,
      currentStart: start,
      currentEnd: end,
      next: Prayer.fajr,
      nextAt: tomorrowFajr,
      nextIsTomorrow: true,
    );
  }
}

IconData _prayerIcon(Prayer p) => switch (p) {
  Prayer.fajr => Icons.wb_twilight_rounded,
  Prayer.dhuhr => Icons.light_mode_rounded,
  Prayer.asr => Icons.wb_cloudy_rounded,
  Prayer.maghrib => Icons.brightness_4_rounded,
  Prayer.isha => Icons.nightlight_round,
};

/// Today's prayer times for the user's district, the user's own times, the per-prayer alarms and the prayer switches.
/// Embedded as a tab ([inTab]; the home screen now shows the Ibadat hub instead) it also leads to Ramadan: the
/// Ramadan card in season, and a row to its page all year.
class PrayerTimesView extends StatefulWidget {
  const PrayerTimesView({super.key, this.inTab = false});
  final bool inTab;

  @override
  State<PrayerTimesView> createState() => _PrayerTimesViewState();
}

class _PrayerTimesViewState extends State<PrayerTimesView> {
  Timer? _tick;
  bool _tomorrow = false;

  @override
  void initState() {
    super.initState();
    // the list's Passed / Now / Next pills; the hero counts down on its own, every second
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) => _body(context),
  );

  /// "৫ মিনিট পরে" / "নিজের সময়" under a prayer the user changed.
  String? _tag(PrayerAdjust a) {
    if (a.fixed != null) return tr('Your time', 'নিজের সময়');
    if (a.offset == 0) return null;
    return tr(
      '${a.offset > 0 ? '+' : '−'}${a.offset.abs()} min',
      '${n(a.offset.abs())} মিনিট ${a.offset > 0 ? 'পরে' : 'আগে'}',
    );
  }

  Future<void> _pickGap(BuildContext context) async {
    final v = await showOptionSheet<int>(
      context,
      title: tr('“Before / after” a prayer', 'নামাজের “আগে / পরে”'),
      options: {
        for (final m in kAnchorGapOptions) m: tr('$m minutes', '${n(m)} মিনিট'),
      },
      selected: appState.prayerCustom.gap,
      footer: tr(
        '“Before Asr” reminds you this long before Asr; “after Asr” this long after it.',
        '“আসরের আগে” মানে আসরের এত মিনিট আগে, “আসরের পরে” মানে এত মিনিট পরে।',
      ),
    );
    if (v != null) {
      await appState.setPrayerCustom(appState.prayerCustom.withGap(v));
    }
  }

  String _leadLabel(int m) => m == 0
      ? tr('At the time', 'ঠিক সময়ে')
      : tr('$m min before', '${n(m)} মিনিট আগে');

  Future<void> _pickLead(BuildContext context) async {
    final v = await showOptionSheet<int>(
      context,
      title: tr('Remind me before', 'কতক্ষণ আগে জানাবে'),
      options: {for (final m in kPrayerLeadOptions) m: _leadLabel(m)},
      selected: appState.prayerAlarms.lead,
      footer: tr(
        'The alarm rings this long before each prayer you switched on.',
        'যে ওয়াক্তের অ্যালার্ম চালু আছে, তার এত আগে বাজবে।',
      ),
    );
    if (v != null) {
      await appState.setPrayerAlarms(appState.prayerAlarms.withLead(v));
    }
  }

  Future<void> _edit(
    BuildContext context,
    Prayer p,
    DateTime calculated,
  ) async {
    final r = await showModalBottomSheet<PrayerAdjust>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _AdjustSheet(
        prayer: p,
        calculated: calculated,
        current: appState.prayerCustom.of(p),
      ),
    );
    if (r != null) {
      await appState.setPrayerCustom(appState.prayerCustom.withAdjust(p, r));
    }
  }

  void _toggleBell(Prayer p, DateTime day) {
    final on = !appState.prayerAlarms.enabled.contains(p);
    HapticFeedback.selectionClick();
    appState.setPrayerAlarm(p, on);
    if (on) {
      final lead = appState.prayerAlarms.lead;
      showToast(
        lead == 0
            ? tr(
                'Alarm will ring at ${waqtName(p, day)} time',
                '${waqtGenitive(p, day)} সময় অ্যালার্ম বাজবে',
              )
            : tr(
                'Alarm will ring $lead min before ${waqtName(p, day)}',
                '${waqtGenitive(p, day)} ${n(lead)} মিনিট আগে অ্যালার্ম বাজবে',
              ),
      );
    }
  }

  void _showInfo(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('How the times are worked out', 'সময় কীভাবে হিসাব হয়'),
                style: Theme.of(ctx).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (final t in [
                tr(
                  'Start of each prayer, calculated on your phone with the Islamic Foundation Bangladesh method (Hanafi Asr). Tap a prayer to move it by a few minutes or set your mosque’s time.',
                  'প্রতিটি ওয়াক্ত শুরুর সময়, ইসলামিক ফাউন্ডেশন বাংলাদেশের পদ্ধতিতে (আসর হানাফি) ফোনেই হিসাব করা। কোনো ওয়াক্তে চাপ দিয়ে কয়েক মিনিট আগে-পিছে করুন বা মসজিদের সময় বসান।',
                ),
                tr(
                  'A waqt ends when the next one starts: Fajr at sunrise, Dhuhr when Asr starts, Asr at sunset (Maghrib), Maghrib when Isha starts, and Isha at the next Fajr.',
                  'এক ওয়াক্ত শেষ হয় পরেরটা শুরু হলে: ফজর সূর্যোদয়ে, যোহর আসর শুরুতে, আসর সূর্যাস্তে (মাগরিবে), মাগরিব এশা শুরুতে, আর এশা পরের ফজরে।',
                ),
                tr(
                  'Say or type it: “after Asr call mom”, “before Maghrib buy bread”, “after Jumu’ah haircut”. Before / after = the minutes chosen in Settings (after Maghrib: at most 20). The time moves with the prayer every day.',
                  'বলুন বা লিখুন: “আসরের পরে মাকে ফোন”, “মাগরিবের আগে বাজার”, “জুমার পরে চুল কাটা”। আগে / পরে = সেটিংসে বেছে নেওয়া মিনিট (মাগরিবের পরে সর্বোচ্চ ২০)। সময়টা প্রতিদিন নামাজের সাথে মিলিয়ে বদলায়।',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    t,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.45,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final now = AppState.clock();
    final d = appState.ramadanDistrict;
    final today = DateTime(now.year, now.month, now.day);
    final day = _tomorrow
        ? DateTime(today.year, today.month, today.day + 1)
        : today;
    final calc = prayerTimes(day, d);
    final custom = appState.prayerCustom;
    DateTime at(Prayer p) => prayerStartFor(day, p, d, custom);
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final st = WaqtState.of(now, d, custom);
    final alarms = appState.prayerAlarms;

    return ListView(
      primary: false,
      padding: EdgeInsets.only(bottom: widget.inTab ? 120 : 40),
      children: [
        // the tab is also the way into Ramadan: its card in season, a row to its page all year
        if (widget.inTab && appState.showRamadan)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: RamadanCard(),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: _PrayerHero(district: d, custom: custom),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  key: const ValueKey('day-segment'),
                  segments: [
                    ButtonSegment(value: false, label: Text(tr('Today', 'আজ'))),
                    ButtonSegment(
                      value: true,
                      label: Text(tr('Tomorrow', 'আগামীকাল')),
                    ),
                  ],
                  selected: {_tomorrow},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) =>
                      setState(() => _tomorrow = s.first),
                ),
              ),
              IconButton(
                key: const ValueKey('open-qibla'),
                tooltip: tr('Qibla compass', 'কিবলা কম্পাস'),
                icon: IslamicIcon(
                  IslamicGlyph.qibla,
                  color: AppColors.today(b),
                ),
                onPressed: () => openQibla(context),
              ),
              IconButton(
                key: const ValueKey('prayer-info'),
                tooltip: tr(
                  'How times are calculated',
                  'সময় কীভাবে হিসাব হয়',
                ),
                icon: const Icon(Icons.info_outline_rounded),
                onPressed: () => _showInfo(context),
              ),
            ],
          ),
        ),
        for (final p in Prayer.values) ...[
          _PrayerCard(
            key: ValueKey('prayer-${p.name}'),
            prayer: p,
            name: waqtName(p, day),
            time: prayerTimeLabel(p, at(p)),
            tag: _tag(custom.of(p)),
            status: _tomorrow
                ? _Status.none
                : p == st.current
                ? _Status.now
                : (p == st.next && !st.nextIsTomorrow)
                ? _Status.next
                : at(p).isBefore(now)
                ? _Status.passed
                : _Status.none,
            alarmOn: alarms.enabled.contains(p),
            onBell: () => _toggleBell(p, day),
            onTap: _tomorrow ? null : () => _edit(context, p, calc[p]),
          ),
          if (p == Prayer.fajr) _SunriseRow(time: timeLabel(calc.sunrise)),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
          child: Text(
            tr(
              'Calculated on your phone. Tap a prayer to adjust its time; tap the bell for an alarm.',
              'ফোনেই হিসাব করা। সময় বদলাতে ওয়াক্তে চাপুন, অ্যালার্মের জন্য ঘণ্টায়।',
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
            caption: tr('Prayer alarms', 'নামাজের অ্যালার্ম'),
            children: [
              SettingsRow(
                key: const ValueKey('alarm-all'),
                icon: Icons.alarm_on_rounded,
                title: tr('Alarm for every prayer', 'সব ওয়াক্তের অ্যালার্ম'),
                subtitle: alarms.any
                    ? tr(
                        '${alarms.enabled.length} of 5 on',
                        '৫টির মধ্যে ${n(alarms.enabled.length)}টি চালু',
                      )
                    : tr('All off', 'সব বন্ধ'),
                color: AppColors.warn(b),
                showChevron: false,
                trailing: Switch(
                  value: alarms.all,
                  onChanged: (v) => appState.setPrayerAlarms(alarms.withAll(v)),
                ),
                onTap: () =>
                    appState.setPrayerAlarms(alarms.withAll(!alarms.all)),
              ),
              SettingsRow(
                key: const ValueKey('alarm-lead'),
                icon: Icons.timer_outlined,
                title: tr('Remind me before', 'কতক্ষণ আগে জানাবে'),
                color: AppColors.today(b),
                value: _leadLabel(alarms.lead),
                onTap: () => _pickLead(context),
              ),
              SettingsRow(
                key: const ValueKey('alarm-help'),
                icon: Icons.help_outline_rounded,
                title: tr(
                  'Alarms not ringing on time?',
                  'অ্যালার্ম ঠিক সময়ে বাজছে না?',
                ),
                color: AppColors.tomorrow(b),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AlarmReliabilityScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Text(
            tr(
              'Rings like an alarm clock, even with the phone on silent. Set for the next 7 days and renewed whenever you open the app.',
              'অ্যালার্ম ঘড়ির মতো বাজে, ফোন সাইলেন্টে থাকলেও। পরের ৭ দিনের জন্য সেট থাকে, অ্যাপ খুললেই নতুন করে সেট হয়।',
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
              if (widget.inTab)
                SettingsRow(
                  key: const ValueKey('ramadan-row'),
                  icon: Icons.dark_mode_rounded,
                  title: tr('Ramadan', 'রমজান'),
                  subtitle: tr(
                    'Sehri & Iftar, timetable, alarms, Ramadan goals',
                    'সেহরি-ইফতার, সময়সূচি, অ্যালার্ম, রমজানের লক্ষ্য',
                  ),
                  color: AppColors.warn(b),
                  onTap: () => openRamadan(context),
                ),
              SettingsRow(
                key: const ValueKey('prayer-district'),
                icon: Icons.place_rounded,
                title: tr('District', 'জেলা'),
                color: AppColors.today(b),
                value: isBn ? d.bn : d.en,
                onTap: () => pickDistrict(context),
              ),
              SettingsRow(
                key: const ValueKey('prayer-gap'),
                icon: Icons.timelapse_rounded,
                title: tr('“Before / after” a prayer', 'নামাজের “আগে / পরে”'),
                subtitle: tr(
                  'How many minutes before or after the prayer to remind you',
                  'নামাজের কত মিনিট আগে বা পরে মনে করাবে',
                ),
                color: AppColors.warn(b),
                value: tr('${custom.gap} min', '${n(custom.gap)} মিনিট'),
                onTap: () => _pickGap(context),
              ),
              if (custom.adjust.isNotEmpty)
                SettingsRow(
                  key: const ValueKey('prayer-reset'),
                  icon: Icons.restart_alt_rounded,
                  title: tr(
                    'Back to the calculated times',
                    'হিসাব করা সময়ে ফিরে যান',
                  ),
                  color: AppColors.tomorrow(b),
                  showChevron: false,
                  onTap: () =>
                      appState.setPrayerCustom(PrayerCustom(gap: custom.gap)),
                ),
              SettingsRow(
                key: const ValueKey('prayer-toggle'),
                icon: Icons.mosque_rounded,
                title: tr(
                  'Reminders by prayer time',
                  'নামাজের সময় ধরে রিমাইন্ডার',
                ),
                subtitle: tr(
                  '“By prayer time” in the task form and on task cards',
                  'কাজের ফর্মে “নামাজ ধরে” আর কাজের কার্ডে নামাজের সময়',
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
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 0),
          child: Text(
            tr(
              'Tip: say “after Asr call mom” to tie a task to a prayer. More in the ℹ️ above.',
              'টিপ: “আসরের পরে মাকে ফোন” বললে কাজটা নামাজের সাথে বাঁধা থাকে। বিস্তারিত ওপরের ℹ️-তে।',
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

enum _Status { none, passed, now, next }

/// The top card: date, district, the next prayer with a live countdown, and how long the current waqt has left.
/// It ticks every second on its own, so the rest of the screen is not rebuilt.
class _PrayerHero extends StatefulWidget {
  const _PrayerHero({required this.district, required this.custom});
  final District district;
  final PrayerCustom custom;

  @override
  State<_PrayerHero> createState() => _PrayerHeroState();
}

class _PrayerHeroState extends State<_PrayerHero> {
  Timer? _t;
  final _now = ValueNotifier<DateTime>(AppState.clock());

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      _now.value = AppState.clock();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.district;
    final now0 = AppState.clock();
    final hijri = toHijriDate(now0, adjustDays: appState.hijriAdjust);
    final bangla = toBanglaDate(now0);
    const white = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.78);
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      key: const ValueKey('hero-date'),
                      longDate(now0),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isBn ? '${bangla.bangla} · ${hijri.bangla}' : hijri.latin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: soft, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Material(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: const StadiumBorder(),
                  child: InkWell(
                    key: const ValueKey('hero-district'),
                    customBorder: const StadiumBorder(),
                    onTap: () => pickDistrict(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.place_rounded,
                            size: 14,
                            color: white,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              isBn ? d.bn : d.en,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ValueListenableBuilder<DateTime>(
            valueListenable: _now,
            builder: (context, now, _) {
              final st = WaqtState.of(now, d, widget.custom);
              final nextDay = st.nextIsTomorrow
                  ? DateTime(now.year, now.month, now.day + 1)
                  : DateTime(now.year, now.month, now.day);
              final name = waqtName(st.next, nextDay);
              final left = countdownLabel(st.nextAt.difference(now));
              final end = st.currentEnd, start = st.currentStart;
              final cur = st.current;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    st.nextIsTomorrow
                        ? tr('Next · tomorrow', 'পরের ওয়াক্ত · আগামীকাল')
                        : tr('Next prayer', 'পরের ওয়াক্ত'),
                    style: TextStyle(
                      color: soft,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: white,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        prayerTimeLabel(st.next, st.nextAt),
                        style: const TextStyle(
                          color: white,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr('$name in $left', '$name শুরু হতে $left'),
                    key: const ValueKey('next-prayer'),
                    style: const TextStyle(
                      color: AppColors.aqua,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  if (cur != null && end != null && start != null) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        key: const ValueKey('waqt-progress'),
                        minHeight: 5,
                        value:
                            (now.difference(start).inSeconds /
                                    end.difference(start).inSeconds)
                                .clamp(0.0, 1.0),
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                        valueColor: const AlwaysStoppedAnimation(
                          AppColors.aqua,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr(
                        'This waqt ends ${timeLabel(end)} · ${countdownLabel(end.difference(now))} left',
                        'এই ওয়াক্ত শেষ হবে ${timeLabel(end)} — ${countdownLabel(end.difference(now))} বাকি',
                      ),
                      key: const ValueKey('waqt-end'),
                      style: TextStyle(color: soft, fontSize: 12.5),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One prayer: icon, name, status, time, and its alarm bell.
class _PrayerCard extends StatelessWidget {
  const _PrayerCard({
    super.key,
    required this.prayer,
    required this.name,
    required this.time,
    required this.status,
    required this.alarmOn,
    required this.onBell,
    this.tag,
    this.onTap,
  });
  final Prayer prayer;
  final String name, time;
  final String? tag;
  final _Status status;
  final bool alarmOn;
  final VoidCallback onBell;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final now = status == _Status.now;
    final dim = status == _Status.passed;
    final fg = dim
        ? scheme.onSurface.withValues(alpha: 0.55)
        : scheme.onSurface;
    final pill = switch (status) {
      _Status.now => (tr('Now', 'চলছে'), AppColors.amber, AppColors.navy),
      _Status.next => (
        tr('Next', 'পরের'),
        AppColors.tomorrowFill(b),
        AppColors.onAccent(AppColors.tomorrowFill(b)),
      ),
      _Status.passed => (
        tr('Passed', 'শেষ'),
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      _Status.none => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: now
            ? AppColors.amber.withValues(alpha: 0.16)
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: now
                ? AppColors.amber.withValues(alpha: 0.7)
                : scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 0, 10),
                  child: Row(
                    children: [
                      IconTile(
                        icon: _prayerIcon(prayer),
                        color: now ? AppColors.warn(b) : AppColors.today(b),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: now
                                    ? FontWeight.w800
                                    : FontWeight.w700,
                                fontSize: 16,
                                color: fg,
                              ),
                            ),
                            if (pill != null || tag != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 2,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (pill != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: pill.$2,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          pill.$1,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: pill.$3,
                                          ),
                                        ),
                                      ),
                                    if (tag != null)
                                      Text(
                                        tag!,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.today(b),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        time,
                        style: TextStyle(
                          fontWeight: now ? FontWeight.w800 : FontWeight.w600,
                          fontSize: 15,
                          color: fg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_rounded,
                          size: 14,
                          color: scheme.outline,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              key: ValueKey('alarm-bell-${prayer.name}'),
              tooltip: alarmOn
                  ? tr(
                      'Alarm on — tap to turn off',
                      'অ্যালার্ম চালু — বন্ধ করতে চাপুন',
                    )
                  : tr(
                      'Alarm off — tap to turn on',
                      'অ্যালার্ম বন্ধ — চালু করতে চাপুন',
                    ),
              onPressed: onBell,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Icon(
                  alarmOn
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  key: ValueKey(alarmOn),
                  color: alarmOn ? AppColors.warn(b) : scheme.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sunrise: when Fajr ends. A smaller, dim row without an alarm.
class _SunriseRow extends StatelessWidget {
  const _SunriseRow({required this.time});
  final String time;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 4),
      child: Row(
        children: [
          Icon(Icons.wb_sunny_outlined, size: 16, color: scheme.outline),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr('Sunrise · Fajr ends', 'সূর্যোদয় · ফজর শেষ'),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            time,
            style: TextStyle(
              fontSize: 13,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Change one prayer: move the calculated time by a few minutes, or set a fixed time (e.g. the mosque's jamaat).
class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({
    required this.prayer,
    required this.calculated,
    required this.current,
  });
  final Prayer prayer;
  final DateTime calculated;
  final PrayerAdjust current;

  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends State<_AdjustSheet> {
  late bool _fixed = widget.current.fixed != null;
  late int _offset = widget.current.offset;
  late int _fixedMin =
      widget.current.fixed ??
      widget.calculated.hour * 60 + widget.calculated.minute;

  DateTime get _result => _fixed
      ? DateTime(
          widget.calculated.year,
          widget.calculated.month,
          widget.calculated.day,
          _fixedMin ~/ 60,
          _fixedMin % 60,
        )
      : widget.calculated.add(Duration(minutes: _offset));

  Widget _step(int delta) => OutlinedButton(
    key: ValueKey('adjust-${delta > 0 ? '+' : ''}$delta'),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(52, 44),
      padding: EdgeInsets.zero,
    ),
    onPressed: () => setState(() => _offset = (_offset + delta).clamp(-60, 60)),
    child: Text(
      delta > 0 ? '+${n(delta)}' : '−${n(-delta)}',
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = widget.prayer;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                '${prayerName(p)} time',
                '${bnPossessive(prayerName(p))} সময়',
              ),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              tr(
                'Calculated: ${prayerTimeLabel(p, widget.calculated)}',
                'হিসাব অনুযায়ী: ${prayerTimeLabel(p, widget.calculated)}',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            SegmentedButton<bool>(
              key: const ValueKey('adjust-mode'),
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(tr('Move it', 'আগে-পিছে করুন')),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(tr('Fixed time', 'নির্দিষ্ট সময়')),
                ),
              ],
              selected: {_fixed},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _fixed = s.first),
            ),
            const SizedBox(height: 16),
            if (!_fixed)
              Row(
                children: [
                  _step(-5),
                  const SizedBox(width: 6),
                  _step(-1),
                  Expanded(
                    child: Text(
                      _offset == 0
                          ? tr('as calculated', 'হিসাব মতো')
                          : tr(
                              '${_offset > 0 ? '+' : '−'}${_offset.abs()} min',
                              '${n(_offset.abs())} মিনিট ${_offset > 0 ? 'পরে' : 'আগে'}',
                            ),
                      key: const ValueKey('adjust-offset'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  _step(1),
                  const SizedBox(width: 6),
                  _step(5),
                ],
              )
            else
              OutlinedButton.icon(
                key: const ValueKey('adjust-pick-time'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () async {
                  final t = await showEasyTimePicker(
                    context,
                    initial: TimeOfDay(
                      hour: _fixedMin ~/ 60,
                      minute: _fixedMin % 60,
                    ),
                  );
                  if (t != null) {
                    setState(() => _fixedMin = t.hour * 60 + t.minute);
                  }
                },
                icon: const Icon(Icons.schedule_rounded),
                label: Text(tr('Choose the time', 'সময় বাছুন')),
              ),
            const SizedBox(height: 14),
            Text(
              tr(
                'Your ${prayerName(p)}: ${prayerTimeLabel(p, _result)}',
                'আপনার ${prayerName(p)}: ${prayerTimeLabel(p, _result)}',
              ),
              key: const ValueKey('adjust-result'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (_fixed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr(
                    'The same clock time every day — prayer times move through the year, so check it now and then.',
                    'প্রতিদিন একই সময় থাকবে — বছরজুড়ে নামাজের সময় বদলায়, তাই মাঝে মাঝে মিলিয়ে নিন।',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    key: const ValueKey('adjust-reset'),
                    onPressed: () =>
                        Navigator.pop(context, const PrayerAdjust()),
                    child: Text(tr('As calculated', 'হিসাব মতো রাখুন')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('adjust-save'),
                    onPressed: () => Navigator.pop(
                      context,
                      _fixed
                          ? PrayerAdjust(fixed: _fixedMin)
                          : PrayerAdjust(offset: _offset),
                    ),
                    child: Text(tr('Save', 'সেভ করুন')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
