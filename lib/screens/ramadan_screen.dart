import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/dates.dart';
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
                  timeLabel(today.iftar),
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
      appBar: AppBar(title: Text(tr('Ramadan', 'রমজান'))),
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

  Future<void> _pickDistrict(BuildContext context) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => _DistrictPicker(selected: appState.ramadanDistrictId),
    );
    if (v != null) {
      HapticFeedback.selectionClick();
      appState.setRamadanDistrict(v);
    }
  }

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

    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Text(
            tr(
              'Timetable · ${_place(d)} · ${fullDate(r.start)} – ${fullDate(r.days.last)}',
              'সময়সূচি · ${_place(d)} · ${fullDate(r.start)} – ${fullDate(r.days.last)}',
            ),
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        _Timetable(days: r.days, district: d, today: today),
      ],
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

class _Timetable extends StatelessWidget {
  const _Timetable({
    required this.days,
    required this.district,
    required this.today,
  });
  final List<DateTime> days;
  final District district;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
    );
    Widget row(List<Widget> cells, {Color? fill, Key? key}) => Container(
      key: key,
      color: fill,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 44, child: cells[0]),
          Expanded(flex: 5, child: cells[1]),
          Expanded(flex: 4, child: cells[2]),
          Expanded(flex: 4, child: cells[3]),
        ],
      ),
    );
    return Column(
      children: [
        row([
          Text(tr('Day', 'রোজা'), style: head),
          Text(tr('Date', 'তারিখ'), style: head),
          Text(tr('Sehri ends', 'সেহরি শেষ'), style: head),
          Text(tr('Iftar', 'ইফতার'), style: head),
        ]),
        for (var i = 0; i < days.length; i++)
          Builder(
            builder: (context) {
              final t = fastTimes(days[i], district);
              final isToday = days[i] == today;
              final style = TextStyle(
                fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                fontSize: 13.5,
              );
              String clock(DateTime d) => nums(
                '${d.hour > 12 ? d.hour - 12 : d.hour}:${d.minute.toString().padLeft(2, '0')}',
              );
              return row(
                [
                  Text(n(i + 1), style: style),
                  Text(
                    shortDate(days[i]),
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(clock(t.sehri), style: style),
                  Text(clock(t.iftar), style: style),
                ],
                key: ValueKey('ramadan-day-${i + 1}'),
                fill: isToday
                    ? AppColors.amber.withValues(alpha: 0.16)
                    : (i.isOdd ? scheme.surfaceContainerLow : null),
              );
            },
          ),
      ],
    );
  }
}

class _DistrictPicker extends StatefulWidget {
  const _DistrictPicker({required this.selected});
  final String selected;

  @override
  State<_DistrictPicker> createState() => _DistrictPickerState();
}

class _DistrictPickerState extends State<_DistrictPicker> {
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
