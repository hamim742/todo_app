import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/app_links.dart' show shareImageFile;
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/bangla_calendar.dart' show toHijriDate;
import '../utils/dates.dart';
import '../utils/prayer_anchor.dart';
import '../utils/prayer_times.dart';
import '../utils/ramadan.dart';
import '../widgets/settings_widgets.dart';

/// Night-sky card colours: white text and amber accents stay readable on both.
const _night = LinearGradient(
  colors: [Color(0xFF0B1A33), AppColors.navy],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

String _place(District d) => isBn ? d.bn : d.en;

String _leadLabel(FastEvent e, int? m) {
  if (m == null) return tr('Off', 'বন্ধ');
  if (m == 0) return tr('At Iftar time', 'ইফতারের সময়েই');
  return e == FastEvent.sehri
      ? tr('$m min before it ends', 'শেষ হওয়ার ${n(m)} মিনিট আগে')
      : tr('$m min before', '${n(m)} মিনিট আগে');
}

/// The district picker (searchable); saves the choice. Shared by Ramadan and prayer times.
Future<void> pickDistrict(BuildContext context) async {
  final v = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => DistrictPicker(selected: appState.ramadanDistrictId),
  );
  if (v != null) {
    HapticFeedback.selectionClick();
    await appState.setRamadanDistrict(v);
  }
}

void openRamadan(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const RamadanScreen()));

// ------------------------------------------------------------------ Today card

/// Sehri / Iftar countdown on the Today tab during Ramadan, and "Ramadan is coming" in the days before.
class RamadanCard extends StatefulWidget {
  const RamadanCard({super.key});

  @override
  State<RamadanCard> createState() => _RamadanCardState();
}

class _RamadanCardState extends State<RamadanCard> {
  Timer? _tick;

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    appState.addListener(_changed); // district / alarm / calendar changes
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _changed());
  }

  @override
  void dispose() {
    appState.removeListener(_changed);
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = AppState.clock();
    final r = appState.ramadan(now);
    final d = appState.ramadanDistrict;
    const white70 = Color(0xB3FFFFFF);

    Widget body;
    if (!r.isOn) {
      final left = r.daysUntil(now);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(tr('Ramadan is coming', 'রমজান আসছে')),
          const SizedBox(height: 8),
          Text(
            left <= 1
                ? tr(
                    'First fast tomorrow (approx.)',
                    'আগামীকাল প্রথম রোজা (আনুমানিক)',
                  )
                : tr('$left days to go', 'আর ${n(left)} দিন'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            tr(
              'First fast ${shortDate(r.start)} · depends on the moon sighting',
              'প্রথম রোজা ${shortDate(r.start)} · চাঁদ দেখার ওপর নির্ভর করবে',
            ),
            style: const TextStyle(color: white70, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _button(
            key: const ValueKey('ramadan-prepare'),
            icon: Icons.checklist_rounded,
            label: tr('Get ready', 'প্রস্তুতি নিন'),
            onTap: () => openRamadan(context),
          ),
        ],
      );
    } else {
      final next = nextFastEvent(now, r, d);
      final today = fastTimes(now, d);
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title(
            tr(
              'Ramadan ${r.dayNumber} · ${_place(d)}',
              'রমজান ${n(r.dayNumber)} · ${_place(d)}',
            ),
          ),
          const SizedBox(height: 8),
          if (next == null)
            Text(
              tr('Eid Mubarak in advance!', 'অগ্রিম ঈদ মোবারক!'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            )
          else ...[
            Text(
              next.event == FastEvent.sehri
                  ? tr('Sehri ends in', 'সেহরি শেষ হতে বাকি')
                  : tr('Iftar in', 'ইফতারের বাকি'),
              style: const TextStyle(color: white70, fontSize: 13),
            ),
            Text(
              countdownLabel(next.at.difference(now)),
              key: const ValueKey('ramadan-countdown'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _timeTile(
                  tr('Sehri ends', 'সেহরি শেষ'),
                  timeLabel(today.sehri),
                  Icons.nights_stay_rounded,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _timeTile(
                  tr('Iftar', 'ইফতার'),
                  iftarTimeLabel(today.iftar),
                  Icons.wb_twilight_rounded,
                ),
              ),
            ],
          ),
          if (appState.sehriAlarmLead == null) ...[
            const SizedBox(height: 10),
            _button(
              key: const ValueKey('ramadan-sehri-alarm'),
              icon: Icons.alarm_add_rounded,
              label: tr(
                'Turn on the Sehri alarm',
                'সেহরির অ্যালার্ম চালু করুন',
              ),
              onTap: () {
                HapticFeedback.selectionClick();
                appState.setFastAlarm(FastEvent.sehri, 45);
                showToast(
                  tr(
                    'Sehri alarm on · 45 min before it ends',
                    'সেহরির অ্যালার্ম চালু · শেষ হওয়ার ৪৫ মিনিট আগে',
                  ),
                );
              },
            ),
          ],
        ],
      );
    }

    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('ramadan-card'),
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        decoration: BoxDecoration(
          gradient: _night,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => openRamadan(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: body,
            ),
          ),
        ),
      ),
    );
  }

  Widget _title(String text) => Row(
    children: [
      const Icon(Icons.dark_mode_rounded, color: AppColors.amber, size: 20),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.amber,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      const Icon(Icons.chevron_right_rounded, color: Color(0xB3FFFFFF)),
    ],
  );

  Widget _timeTile(String label, String time, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(icon, color: AppColors.amber, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  time,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _button({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => FilledButton.icon(
    key: key,
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.amber,
      foregroundColor: const Color(0xFF1F1300),
      visualDensity: VisualDensity.compact,
    ),
    onPressed: onTap,
    icon: Icon(icon, size: 18),
    label: Text(label),
  );
}

// ------------------------------------------------------------------ full screen

class RamadanScreen extends StatelessWidget {
  const RamadanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Ramadan', 'রমজান')),
        actions: [
          IconButton(
            key: const ValueKey('ramadan-download'),
            tooltip: tr('Download timetable', 'সময়সূচি ডাউনলোড'),
            icon: const Icon(Icons.download_rounded),
            onPressed: () => openRamadanPoster(context),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) => _RamadanBody(),
      ),
    );
  }
}

class _RamadanBody extends StatelessWidget {
  // not const: it must rebuild whenever appState notifies
  // ignore: prefer_const_constructors_in_immutables
  _RamadanBody();

  Future<void> _pickDistrict(BuildContext context) => pickDistrict(context);

  Future<void> _pickLead(BuildContext context, FastEvent e) async {
    final options = e == FastEvent.sehri
        ? kSehriLeadOptions
        : kIftarLeadOptions;
    final current = e == FastEvent.sehri
        ? appState.sehriAlarmLead
        : appState.iftarAlarmLead;
    final v = await showOptionSheet<int>(
      context,
      title: e == FastEvent.sehri
          ? tr('Sehri alarm', 'সেহরির অ্যালার্ম')
          : tr('Iftar reminder', 'ইফতারের রিমাইন্ডার'),
      options: {
        -1: _leadLabel(e, null),
        for (final m in options) m: _leadLabel(e, m),
      },
      selected: current ?? -1,
      footer: e == FastEvent.sehri
          ? tr(
              'Rings like an alarm clock, so it wakes you even on silent mode.',
              'অ্যালার্ম ঘড়ির মতো বাজবে, তাই ফোন সাইলেন্টে থাকলেও ঘুম ভাঙাবে।',
            )
          : null,
    );
    if (v == null) return;
    HapticFeedback.selectionClick();
    await appState.setFastAlarm(e, v < 0 ? null : v);
  }

  Future<void> _addGoal(BuildContext context, RamadanGoal kind) async {
    final err = await appState.addRamadanGoal(kind);
    if (!context.mounted) return;
    if (err != null) {
      showToast(err, error: true);
      return;
    }
    showToast(
      tr(
        'Goal added — see it under Goals',
        'লক্ষ্য যোগ হয়েছে — “লক্ষ্য” ট্যাবে দেখুন',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = AppState.clock();
    final r = appState.ramadan(now);
    final d = appState.ramadanDistrict;
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime(now.year, now.month, now.day);

    // one scroll view with everything built, so the timetable's quick jumps can reach any row
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // groups get the same side margins as on the Settings tab (see _pad)
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: RamadanCard(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Text(
              tr(
                'Calculated offline with the Islamic Foundation Bangladesh method. The start of Ramadan follows the moon sighting — if it differs, adjust the Hijri date in Settings → Calendar.',
                'ইসলামিক ফাউন্ডেশন বাংলাদেশের পদ্ধতিতে ফোনেই হিসাব করা। রমজান শুরু হয় চাঁদ দেখার ওপর — মিল না হলে সেটিংস → ক্যালেন্ডার থেকে হিজরি তারিখ মিলিয়ে নিন।',
              ),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _pad(
            SettingsGroup(
              caption: tr('Settings', 'সেটিংস'),
              children: [
                SettingsRow(
                  key: const ValueKey('ramadan-district'),
                  icon: Icons.place_rounded,
                  title: tr('District', 'জেলা'),
                  color: AppColors.today(b),
                  value: _place(d),
                  onTap: () => _pickDistrict(context),
                ),
                SettingsRow(
                  key: const ValueKey('ramadan-sehri-row'),
                  icon: Icons.alarm_rounded,
                  title: tr('Sehri alarm', 'সেহরির অ্যালার্ম'),
                  color: AppColors.warn(b),
                  value: _leadLabel(FastEvent.sehri, appState.sehriAlarmLead),
                  onTap: () => _pickLead(context, FastEvent.sehri),
                ),
                SettingsRow(
                  key: const ValueKey('ramadan-iftar-row'),
                  icon: Icons.notifications_active_rounded,
                  title: tr('Iftar reminder', 'ইফতারের রিমাইন্ডার'),
                  color: AppColors.warn(b),
                  value: _leadLabel(FastEvent.iftar, appState.iftarAlarmLead),
                  onTap: () => _pickLead(context, FastEvent.iftar),
                ),
                SettingsRow(
                  key: const ValueKey('ramadan-toggle'),
                  icon: Icons.dark_mode_rounded,
                  title: tr('Show on the Today screen', 'আজ স্ক্রিনে দেখাও'),
                  subtitle: tr(
                    'During Ramadan and $kRamadanLeadDays days before',
                    'রমজানে আর তার ${n(kRamadanLeadDays)} দিন আগে থেকে',
                  ),
                  color: AppColors.tomorrow(b),
                  showChevron: false,
                  trailing: Switch(
                    value: appState.ramadanEnabled,
                    onChanged: appState.setRamadanEnabled,
                  ),
                  onTap: () =>
                      appState.setRamadanEnabled(!appState.ramadanEnabled),
                ),
              ],
            ),
          ),
          _pad(
            SettingsGroup(
              caption: tr('Ramadan goals', 'রমজানের লক্ষ্য'),
              children: [
                _goalRow(
                  context,
                  RamadanGoal.quran,
                  Icons.menu_book_rounded,
                  tr('Finish the Quran', 'কুরআন খতম'),
                  tr(
                    'A daily “read 1 juz” task after Fajr',
                    'প্রতিদিন ফজরের পরে “১ পারা পড়া”',
                  ),
                  b,
                ),
                _goalRow(
                  context,
                  RamadanGoal.eidShopping,
                  Icons.shopping_bag_rounded,
                  tr('Eid shopping', 'ঈদের কেনাকাটা'),
                  tr(
                    'List, clothes and Eid groceries — in time',
                    'লিস্ট, জামাকাপড় আর ঈদের বাজার — সময়মতো',
                  ),
                  b,
                ),
                _goalRow(
                  context,
                  RamadanGoal.zakat,
                  Icons.volunteer_activism_rounded,
                  tr('Zakat & Fitra', 'জাকাত ও ফিতরা'),
                  tr(
                    'Calculate, give Zakat, and Fitra before Eid prayer',
                    'হিসাব, জাকাত দেওয়া, ঈদের নামাজের আগে ফিতরা',
                  ),
                  b,
                ),
              ],
            ),
          ),
          _Timetable(r: r, district: d, today: today, now: now),
        ],
      ),
    );
  }

  Widget _pad(Widget child) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: child,
  );

  Widget _goalRow(
    BuildContext context,
    RamadanGoal kind,
    IconData icon,
    String title,
    String sub,
    Brightness b,
  ) => SettingsRow(
    key: ValueKey('ramadan-goal-${kind.name}'),
    icon: icon,
    title: title,
    subtitle: sub,
    color: AppColors.today(b),
    trailing: const Icon(Icons.add_circle_outline_rounded),
    showChevron: false,
    onTap: () => _addGoal(context, kind),
  );
}

class _Timetable extends StatefulWidget {
  const _Timetable({
    required this.r,
    required this.district,
    required this.today,
    required this.now,
  });
  final RamadanInfo r;
  final District district;
  final DateTime today;
  final DateTime now;

  @override
  State<_Timetable> createState() => _TimetableState();
}

class _TimetableState extends State<_Timetable> {
  final _sectionKeys = {for (final a in Ashra.values) a: GlobalKey()};
  final _todayKey = GlobalKey();

  void _jump(GlobalKey key) {
    final c = key.currentContext;
    if (c == null) return;
    HapticFeedback.selectionClick();
    Scrollable.ensureVisible(
      c,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  Color _ashraColor(Ashra a, Brightness b) => switch (a) {
    Ashra.rahmah => AppColors.today(b),
    Ashra.maghfirah => AppColors.warn(b),
    Ashra.najat => AppColors.tomorrow(b),
  };

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final d = widget.district;
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final days = r.days;
    final todayIndex = days.indexOf(widget.today);
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // title + download
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Timetable · ${_place(d)}', 'সময়সূচি · ${_place(d)}'),
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${fullDate(r.start)} – ${fullDate(days.last)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: const ValueKey('ramadan-download-inline'),
                onPressed: () => openRamadanPoster(context),
                icon: const Icon(Icons.download_rounded, size: 20),
                label: Text(tr('Download', 'ডাউনলোড')),
              ),
            ],
          ),
        ),
        // quick jumps
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              if (todayIndex >= 0) ...[
                ActionChip(
                  key: const ValueKey('ramadan-jump-today'),
                  avatar: const Icon(Icons.today_rounded, size: 18),
                  label: Text(tr('Today', 'আজ')),
                  onPressed: () => _jump(_todayKey),
                ),
                const SizedBox(width: 8),
              ],
              for (final a in Ashra.values) ...[
                ActionChip(
                  key: ValueKey('ramadan-jump-${a.name}'),
                  avatar: CircleAvatar(
                    backgroundColor: _ashraColor(a, b),
                    radius: 5,
                  ),
                  label: Text(ashraName(a)),
                  onPressed: () => _jump(_sectionKeys[a]!),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        // column headings
        _TimetableRow(
          cells: [
            Text(tr('Day', 'রোজা'), style: head),
            Text(tr('Date', 'তারিখ'), style: head),
            Text(tr('Sehri ends', 'সেহরি শেষ'), style: head),
            Text(tr('Iftar', 'ইফতার'), style: head),
          ],
        ),
        for (var i = 0; i < days.length; i++) ...[
          if (i == 0 || ashraOf(i + 1) != ashraOf(i))
            _AshraHeader(
              key: _sectionKeys[ashraOf(i + 1)],
              ashra: ashraOf(i + 1),
              length: days.length,
              color: _ashraColor(ashraOf(i + 1), b),
            ),
          _DayRow(
            key: i == todayIndex ? _todayKey : null,
            rowKey: ValueKey('ramadan-day-${i + 1}'),
            dayNumber: i + 1,
            day: days[i],
            times: fastTimes(days[i], d),
            isToday: i == todayIndex,
            isPast: days[i].isBefore(widget.today),
            striped: i.isOdd,
            accent: _ashraColor(ashraOf(i + 1), b),
            onTap: () => _showDay(context, i + 1, days[i]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Text(
            tr(
              'Eid ul-Fitr: ${fullDate(r.eid)} (approx.) · Tap a day for details',
              'ঈদুল ফিতর: ${fullDate(r.eid)} (আনুমানিক) · বিস্তারিত দেখতে কোনো দিনে চাপুন',
            ),
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  void _showDay(BuildContext context, int dayNumber, DateTime day) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _DaySheet(
        dayNumber: dayNumber,
        day: day,
        district: widget.district,
        now: widget.now,
        length: widget.r.length,
      ),
    );
  }
}

class _TimetableRow extends StatelessWidget {
  const _TimetableRow({required this.cells});
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    child: Row(
      children: [
        SizedBox(width: 46, child: cells[0]),
        Expanded(flex: 6, child: cells[1]),
        Expanded(flex: 4, child: cells[2]),
        Expanded(flex: 4, child: cells[3]),
      ],
    ),
  );
}

/// The divider between the three ashras, in the middle of the table.
class _AshraHeader extends StatelessWidget {
  const _AshraHeader({
    super.key,
    required this.ashra,
    required this.length,
    required this.color,
  });
  final Ashra ashra;
  final int length;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (from, to) = ashraRange(ashra, length);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('ashra-${ashra.name}'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ashraTitle(ashra, length),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: scheme.onSurface,
            ),
          ),
          Text(
            ashra == Ashra.najat
                ? tr(
                    'Ramadan $from–$to · Laylatul Qadr is sought on the odd nights',
                    'রমজান ${n(from)}–${n(to)} · এই দশকের বেজোড় রাতে শবে কদর',
                  )
                : tr('Ramadan $from–$to', 'রমজান ${n(from)}–${n(to)}'),
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    super.key,
    required this.rowKey,
    required this.dayNumber,
    required this.day,
    required this.times,
    required this.isToday,
    required this.isPast,
    required this.striped,
    required this.accent,
    required this.onTap,
  });
  final Key rowKey;
  final int dayNumber;
  final DateTime day;
  final FastTimes times;
  final bool isToday, isPast, striped;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // stripes strong enough to follow a row across, in both themes
    final stripe = dark
        ? Colors.white.withValues(alpha: 0.06)
        : AppColors.navy.withValues(alpha: 0.045);
    final main = TextStyle(
      fontSize: 15,
      fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
      color: scheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final sub = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    return Semantics(
      button: true,
      label: tr(
        'Ramadan $dayNumber, ${shortDate(day)}: Sehri ends ${timeLabel(times.sehri)}, Iftar ${iftarTimeLabel(times.iftar)}',
        'রমজান ${n(dayNumber)}, ${shortDate(day)}: সেহরি শেষ ${timeLabel(times.sehri)}, ইফতার ${iftarTimeLabel(times.iftar)}',
      ),
      excludeSemantics: true,
      child: Material(
        key: rowKey,
        color: isToday
            ? AppColors.amber.withValues(alpha: dark ? 0.22 : 0.18)
            : (striped ? stripe : Colors.transparent),
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: isToday
                ? const BoxDecoration(
                    border: Border(
                      left: BorderSide(color: AppColors.amber, width: 4),
                    ),
                  )
                : null,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          n(dayNumber),
                          style: main.copyWith(color: accent),
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                      if (isPast) ...[
                        const SizedBox(width: 3),
                        Icon(
                          Icons.check_rounded,
                          size: 13,
                          color: scheme.outline,
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(dayMonthShort(day), style: main, maxLines: 1),
                      Text(
                        isToday ? tr('Today', 'আজ') : weekdayShort(day),
                        style: isToday
                            ? sub.copyWith(
                                color: AppColors.warn(
                                  Theme.of(context).brightness,
                                ),
                                fontWeight: FontWeight.w800,
                              )
                            : sub,
                        maxLines: 1,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(clock12(times.sehri), style: main),
                ),
                Expanded(
                  flex: 4,
                  child: Text(clock12(times.iftar), style: main),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One day in full: both times with the part of the day, how long the fast is, and a countdown if it's today.
class _DaySheet extends StatelessWidget {
  const _DaySheet({
    required this.dayNumber,
    required this.day,
    required this.district,
    required this.now,
    required this.length,
  });
  final int dayNumber, length;
  final DateTime day, now;
  final District district;

  @override
  Widget build(BuildContext context) {
    final t = fastTimes(day, district);
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    String? countdown;
    final sameDay =
        now.year == day.year && now.month == day.month && now.day == day.day;
    if (sameDay && now.isBefore(t.sehri)) {
      countdown = tr(
        'Sehri ends in ${countdownLabel(t.sehri.difference(now))}',
        'সেহরি শেষ হতে বাকি ${countdownLabel(t.sehri.difference(now))}',
      );
    } else if (sameDay && now.isBefore(t.iftar)) {
      countdown = tr(
        'Iftar in ${countdownLabel(t.iftar.difference(now))}',
        'ইফতারের বাকি ${countdownLabel(t.iftar.difference(now))}',
      );
    }
    Widget tile(String label, String value, IconData icon) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.warn(b)),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return SafeArea(
      child: Padding(
        key: const ValueKey('ramadan-day-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Ramadan $dayNumber', 'রমজান ${n(dayNumber)}'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            Text(
              '${longDate(day)} · ${_place(district)} · ${ashraTitle(ashraOf(dayNumber), length)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                tile(
                  tr('Sehri ends', 'সেহরি শেষ'),
                  timeLabel(t.sehri),
                  Icons.nights_stay_rounded,
                ),
                const SizedBox(width: 10),
                tile(
                  tr('Iftar', 'ইফতার'),
                  iftarTimeLabel(t.iftar),
                  Icons.wb_twilight_rounded,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Fast: ${fastLengthLabel(t)}',
                'রোজার সময়: ${fastLengthLabel(t)}',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (countdown != null) ...[
              const SizedBox(height: 4),
              Text(
                countdown,
                key: const ValueKey('ramadan-day-countdown'),
                style: TextStyle(
                  color: AppColors.warn(b),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ download (an image of the whole timetable)

void openRamadanPoster(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const RamadanPosterScreen()));

/// Test seam: replaced in widget tests (the share sheet is a platform plugin).
Future<bool> Function(Uint8List png, String fileName, String text)
shareRamadanImage = shareImageFile;

/// A preview of the printable timetable, with "Save / share image".
class RamadanPosterScreen extends StatefulWidget {
  const RamadanPosterScreen({super.key});

  @override
  State<RamadanPosterScreen> createState() => _RamadanPosterScreenState();
}

class _RamadanPosterScreenState extends State<RamadanPosterScreen> {
  final _boundary = GlobalKey();
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    var ok = false;
    try {
      final ro = _boundary.currentContext?.findRenderObject();
      if (ro is RenderRepaintBoundary) {
        final image = await ro.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) {
          final r = appState.ramadan(AppState.clock());
          final d = appState.ramadanDistrict;
          ok = await shareRamadanImage(
            data.buffer.asUint8List(),
            'gochano-life-ramadan-${r.start.year}-${d.id}.png',
            tr(
              'Ramadan timetable · ${d.en} · Gochano Life',
              'রমজানের সময়সূচি · ${d.bn} · গোছানো লাইফ',
            ),
          );
        }
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      showToast(
        tr(
          "Couldn't save the image — please try again",
          'ছবি সেভ করা গেল না — আবার চেষ্টা করুন',
        ),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = AppState.clock();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Download timetable', 'সময়সূচি ডাউনলোড'))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 110),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: RepaintBoundary(
            key: _boundary,
            child: RamadanPoster(
              r: appState.ramadan(now),
              district: appState.ramadanDistrict,
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('ramadan-save-image'),
        onPressed: _busy ? null : _save,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : const Icon(Icons.download_rounded),
        label: Text(tr('Save / share image', 'ছবি সেভ / শেয়ার করুন')),
      ),
    );
  }
}

/// The printable timetable: always light, fixed width, the three ashras side by side in sections.
class RamadanPoster extends StatelessWidget {
  const RamadanPoster({super.key, required this.r, required this.district});
  final RamadanInfo r;
  final District district;

  static const width = 440.0;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF14213A);
    const muted = Color(0xFF475C72);
    final days = r.days;
    final hijriYear = toHijriDate(
      r.start.add(const Duration(days: 2)),
      adjustDays: appState.hijriAdjust,
    ).year;
    Color tone(Ashra a) => switch (a) {
      Ashra.rahmah => AppColors.blue,
      Ashra.maghfirah => AppColors.amberDeep,
      Ashra.najat => AppColors.skyDeep,
    };
    const cell = TextStyle(
      fontSize: 13,
      color: ink,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget line(List<String> c, {TextStyle style = cell, Color? fill}) =>
        Container(
          color: fill,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          child: Row(
            children: [
              SizedBox(width: 36, child: Text(c[0], style: style)),
              Expanded(flex: 5, child: Text(c[1], style: style)),
              Expanded(flex: 3, child: Text(c[2], style: style)),
              Expanded(flex: 4, child: Text(c[3], style: style)),
              Expanded(flex: 3, child: Text(c[4], style: style)),
            ],
          ),
        );

    return Theme(
      data: buildTheme(Brightness.light), // same font as the app, always light
      child: Material(
        color: Colors.white,
        child: SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                decoration: const BoxDecoration(gradient: _night),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(
                        'Ramadan ${r.start.year} · Sehri & Iftar',
                        'রমজান ${n(hijriYear)} হিজরি · সেহরি ও ইফতার',
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_place(district)} · ${fullDate(r.start)} – ${fullDate(days.last)}',
                      style: const TextStyle(
                        color: AppColors.amber,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              line(
                [
                  tr('#', 'রোজা'),
                  tr('Date', 'তারিখ'),
                  tr('Day', 'বার'),
                  tr('Sehri ends', 'সেহরি শেষ'),
                  tr('Iftar', 'ইফতার'),
                ],
                style: const TextStyle(
                  fontSize: 12,
                  color: muted,
                  fontWeight: FontWeight.w800,
                ),
              ),
              for (var i = 0; i < days.length; i++) ...[
                if (i == 0 || ashraOf(i + 1) != ashraOf(i))
                  Container(
                    margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: tone(ashraOf(i + 1)).withValues(alpha: 0.12),
                      border: Border(
                        left: BorderSide(color: tone(ashraOf(i + 1)), width: 3),
                      ),
                    ),
                    child: Text(
                      ashraTitle(ashraOf(i + 1), days.length),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: tone(ashraOf(i + 1)),
                      ),
                    ),
                  ),
                Builder(
                  builder: (_) {
                    final t = fastTimes(days[i], district);
                    return line([
                      n(i + 1),
                      dayMonthShort(days[i]),
                      weekdayShort(days[i]),
                      clock12(t.sehri),
                      clock12(t.iftar),
                    ], fill: i.isOdd ? const Color(0xFFF1F5F9) : null);
                  },
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Text(
                  tr(
                    'Islamic Foundation Bangladesh method · dates follow the moon sighting · Eid ${fullDate(r.eid)} (approx.) · Gochano Life app',
                    'ইসলামিক ফাউন্ডেশন বাংলাদেশের পদ্ধতি · তারিখ চাঁদ দেখার ওপর নির্ভর করে · ঈদ ${fullDate(r.eid)} (আনুমানিক) · গোছানো লাইফ অ্যাপ',
                  ),
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: muted,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DistrictPicker extends StatefulWidget {
  const DistrictPicker({super.key, required this.selected});
  final String selected;

  @override
  State<DistrictPicker> createState() => _DistrictPickerState();
}

class _DistrictPickerState extends State<DistrictPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = kDistricts
        .where(
          (d) =>
              q.isEmpty || d.en.toLowerCase().contains(q) || d.bn.contains(q),
        )
        .toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const ValueKey('district-search'),
              autofocus: false,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: tr('Search district', 'জেলা খুঁজুন'),
              ),
              onChanged: (v) => setState(() => _q = v),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final d = list[i];
                final sel = d.id == widget.selected;
                return ListTile(
                  key: ValueKey('district-${d.id}'),
                  title: Text(isBn ? d.bn : d.en),
                  subtitle: Text(isBn ? d.en : d.bn),
                  trailing: sel ? const Icon(Icons.check_rounded) : null,
                  selected: sel,
                  onTap: () => Navigator.of(context).pop(d.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
