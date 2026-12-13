import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../l10n/lang.dart';
import '../utils/dates.dart';

/// One part of the day: the 24-hour values it covers, in the order people say them.
class _Part {
  const _Part(this.key, this.en, this.bn, this.hours);
  final String key;
  final String en, bn;
  final List<int> hours;
}

/// Matches `banglaDayPart`: 4–5 ভোর, 6–11 সকাল, 12–14 দুপুর, 15–17 বিকাল, 18–19 সন্ধ্যা, 20–3 রাত.
const _parts = <_Part>[
  _Part('dawn', 'Dawn', 'ভোর', [4, 5]),
  _Part('morning', 'Morning', 'সকাল', [6, 7, 8, 9, 10, 11]),
  _Part('noon', 'Noon', 'দুপুর', [12, 13, 14]),
  _Part('afternoon', 'Afternoon', 'বিকাল', [15, 16, 17]),
  _Part('evening', 'Evening', 'সন্ধ্যা', [18, 19]),
  _Part('night', 'Night', 'রাত', [20, 21, 22, 23, 0, 1, 2, 3]),
];

_Part _partOf(int hour) => _parts.firstWhere((p) => p.hours.contains(hour));

int _h12(int h) => h % 12 == 0 ? 12 : h % 12;

/// A time picker made for people who don't read a 24-hour clock:
/// pick the part of the day (সকাল / বিকাল / রাত…), then the hour, then the minutes — three taps, no dial.
/// Returns null when dismissed.
Future<TimeOfDay?> showEasyTimePicker(
  BuildContext context, {
  required TimeOfDay initial,
  String? title,
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => _EasyTimeSheet(initial: initial, title: title),
  );
}

class _EasyTimeSheet extends StatefulWidget {
  const _EasyTimeSheet({required this.initial, this.title});
  final TimeOfDay initial;
  final String? title;

  @override
  State<_EasyTimeSheet> createState() => _EasyTimeSheetState();
}

class _EasyTimeSheetState extends State<_EasyTimeSheet> {
  late int _hour = widget.initial.hour; // 0–23
  late int _minute = widget.initial.minute;

  void _setHour(int h) => setState(() => _hour = h);

  void _setPart(_Part p) {
    if (p.hours.contains(_hour)) return;
    // keep the same "hour on the clock" when the new part has it (e.g. 5 → বিকাল 5), else its first hour
    final same = p.hours.where((h) => _h12(h) == _h12(_hour));
    setState(() => _hour = same.isNotEmpty ? same.first : p.hours.first);
  }

  void _nudge(int delta) => setState(() {
    final total = (_hour * 60 + _minute + delta) % (24 * 60);
    final t = total < 0 ? total + 24 * 60 : total;
    _hour = t ~/ 60;
    _minute = t % 60;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final part = _partOf(_hour);
    final preview = timeLabel(DateTime(2000, 1, 1, _hour, _minute));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title ?? tr('Pick a time', 'সময় বাছুন'),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            // the chosen time, big, with −1 / +1 minute for exact values
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.primaryContainer.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('time-minus'),
                    tooltip: tr('1 minute earlier', '১ মিনিট আগে'),
                    onPressed: () => _nudge(-1),
                    icon: const Icon(Icons.remove_rounded),
                  ),
                  Expanded(
                    child: Text(
                      preview,
                      key: const ValueKey('time-preview'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onPrimaryContainer,
                          ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('time-plus'),
                    tooltip: tr('1 minute later', '১ মিনিট পরে'),
                    onPressed: () => _nudge(1),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
            _label(context, tr('Part of the day', 'দিনের কোন সময়')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _parts)
                  ChoiceChip(
                    key: ValueKey('part-${p.key}'),
                    label: Text(tr(p.en, p.bn)),
                    selected: p == part,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      _setPart(p);
                    },
                  ),
              ],
            ),
            _label(context, tr('Hour', 'ঘণ্টা')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in part.hours)
                  _Tile(
                    key: ValueKey('hour-$h'),
                    label: n(_h12(h)),
                    selected: h == _hour,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _setHour(h);
                    },
                  ),
              ],
            ),
            _label(context, tr('Minutes', 'মিনিট')),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var m = 0; m < 60; m += 5)
                  _Tile(
                    key: ValueKey('min-$m'),
                    label: n(m.toString().padLeft(2, '0')),
                    selected: m == _minute,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _minute = m);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 18),
            FilledButton(
              key: const ValueKey('time-done'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
              ),
              onPressed: () => Navigator.pop(
                context,
                TimeOfDay(hour: _hour, minute: _minute),
              ),
              child: Text(tr('Set $preview', '$preview — ঠিক আছে')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// A big, easy-to-hit number button.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primary : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 56,
          height: 48,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: selected ? scheme.onPrimary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
