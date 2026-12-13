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
import '../widgets/easy_time_picker.dart';
import '../widgets/settings_widgets.dart';
import 'ramadan_screen.dart' show RamadanCard, openRamadan, pickDistrict;

void openPrayerTimes(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const PrayerTimesScreen()));

/// The prayer page opened from Settings (the same content as the "নামাজ" tab).
class PrayerTimesScreen extends StatelessWidget {
  const PrayerTimesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Prayer times', 'নামাজের সময়'))),
    body: const PrayerTimesView(),
  );
}

/// Today's prayer times for the user's district, the user's own times, and the prayer switches. As the
/// "নামাজ" tab ([inTab]) it also leads to Ramadan: the Ramadan card in season, and a row to its page all year.
class PrayerTimesView extends StatefulWidget {
  const PrayerTimesView({super.key, this.inTab = false});
  final bool inTab;

  @override
  State<PrayerTimesView> createState() => _PrayerTimesViewState();
}

class _PrayerTimesViewState extends State<PrayerTimesView> {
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

  Widget _body(BuildContext context) {
    final now = AppState.clock();
    final d = appState.ramadanDistrict;
    final today = DateTime(now.year, now.month, now.day);
    final calc = prayerTimes(today, d);
    final custom = appState.prayerCustom;
    DateTime at(Prayer p) => prayerStartFor(today, p, d, custom);
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    // the next prayer today (after Isha: tomorrow's Fajr)
    Prayer? next;
    for (final p in Prayer.values) {
      if (at(p).isAfter(now)) {
        next = p;
        break;
      }
    }
    final nextAt = next != null
        ? at(next)
        : prayerStartFor(
            today.add(const Duration(days: 1)),
            Prayer.fajr,
            d,
            custom,
          );

    Widget row(
      String name,
      String time, {
      bool highlight = false,
      Key? key,
      String? tag,
      VoidCallback? onTap,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Material(
        key: key,
        color: highlight
            ? AppColors.amber.withValues(alpha: 0.18)
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: highlight
              ? BorderSide(color: AppColors.amber.withValues(alpha: 0.7))
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontWeight: highlight
                              ? FontWeight.w800
                              : FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      if (tag != null)
                        Text(
                          tag,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.today(b),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  time,
                  style: TextStyle(
                    fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.edit_rounded, size: 16, color: scheme.outline),
                ],
              ],
            ),
          ),
        ),
      ),
    );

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
            prayerTimeLabel(p, at(p)),
            highlight: p == next,
            key: ValueKey('prayer-${p.name}'),
            tag: _tag(custom.of(p)),
            onTap: () => _edit(context, p, calc[p]),
          ),
          if (p == Prayer.fajr)
            row(tr('Sunrise', 'সূর্যোদয়'), timeLabel(calc.sunrise)),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          child: Text(
            tr(
              'Start of each prayer, calculated on your phone with the Islamic Foundation Bangladesh method (Hanafi Asr). Tap a prayer to move it by a few minutes or set your mosque’s time.',
              'প্রতিটি ওয়াক্ত শুরুর সময়, ইসলামিক ফাউন্ডেশন বাংলাদেশের পদ্ধতিতে (আসর হানাফি) ফোনেই হিসাব করা। কোনো ওয়াক্তে চাপ দিয়ে কয়েক মিনিট আগে-পিছে করুন বা মসজিদের সময় বসান।',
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
                  'The Prayer tab and “By prayer time” in the task form',
                  '“নামাজ” ট্যাব আর কাজের ফর্মে “নামাজ ধরে”',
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
              'Say or type it: “after Asr call mom”, “before Maghrib buy bread”, “after Jumu’ah haircut”. Before / after = the minutes chosen above (after Maghrib: at most 20). The time moves with the prayer every day.',
              'বলুন বা লিখুন: “আসরের পরে মাকে ফোন”, “মাগরিবের আগে বাজার”, “জুমার পরে চুল কাটা”। আগে / পরে = ওপরে বেছে নেওয়া মিনিট (মাগরিবের পরে সর্বোচ্চ ২০)। সময়টা প্রতিদিন নামাজের সাথে মিলিয়ে বদলায়।',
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
              tr('${prayerName(p)} time', '${prayerName(p)}-এর সময়'),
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
