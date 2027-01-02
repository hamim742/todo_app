import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../services/app_links.dart' show currentStoreUrl, shareImageFile;
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/weekly_report.dart';

void openWeeklyReport(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const WeeklyReportScreen()));

/// Test seam: replaced in widget tests (the share sheet is a platform plugin).
Future<bool> Function(Uint8List png, String fileName, String text)
shareReportImage = shareImageFile;

/// The weekly report card, ready to share as a picture (1080 × 1350, the Facebook / Instagram portrait size).
class WeeklyReportScreen extends StatefulWidget {
  const WeeklyReportScreen({super.key});

  @override
  State<WeeklyReportScreen> createState() => _WeeklyReportScreenState();
}

class _WeeklyReportScreenState extends State<WeeklyReportScreen> {
  final _boundary = GlobalKey();
  bool _showName = true;
  bool _busy = false;

  String? get _name {
    final name = (appState.user?.name ?? '').trim();
    if (name.isEmpty || name == 'Guest') return null;
    return name.split(RegExp(r'\s+')).first;
  }

  Future<void> _share(WeeklyReport r) async {
    setState(() => _busy = true);
    var ok = false;
    try {
      final ro = _boundary.currentContext?.findRenderObject();
      if (ro is RenderRepaintBoundary) {
        final image = await ro.toImage(pixelRatio: 3);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) {
          final d = r.to;
          ok = await shareReportImage(
            data.buffer.asUint8List(),
            'gochano-life-week-${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.png',
            reportShareText(r, currentStoreUrl()),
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
          "Couldn't share the picture — please try again",
          'ছবি শেয়ার করা গেল না — আবার চেষ্টা করুন',
        ),
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = weeklyReport(appState.tasks, AppState.clock());
    final scheme = Theme.of(context).colorScheme;
    final name = _name;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Weekly report', 'সাপ্তাহিক রিপোর্ট'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: RepaintBoundary(
                key: _boundary,
                child: WeeklyReportCard(
                  report: r,
                  name: _showName ? name : null,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (name != null)
            SwitchListTile(
              key: const ValueKey('report-show-name'),
              value: _showName,
              onChanged: (v) => setState(() => _showName = v),
              title: Text(tr('Show my name', 'আমার নাম দেখাও')),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              tr(
                'Only numbers — your task names are never on the card.',
                'শুধু সংখ্যা — কার্ডে আপনার কাজের নাম থাকে না।',
              ),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('report-share'),
        onPressed: _busy ? null : () => _share(r),
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              )
            : const Icon(Icons.ios_share_rounded),
        label: Text(tr('Share', 'শেয়ার করুন')),
      ),
    );
  }
}

/// The card itself: fixed 360 × 450 logical pixels, same look in light and dark mode.
class WeeklyReportCard extends StatelessWidget {
  const WeeklyReportCard({super.key, required this.report, this.name});
  final WeeklyReport report;
  final String? name;

  static const width = 360.0, height = 450.0;
  static const _dim = Color(0xC7FFFFFF);

  @override
  Widget build(BuildContext context) {
    final r = report;
    final maxCount = r.perDay.fold<int>(0, (m, d) => d.count > m ? d.count : m);
    final change = r.changeFromLastWeek;
    return Theme(
      data: buildTheme(Brightness.light),
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          key: const ValueKey('report-card'),
          width: width,
          height: height,
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(26),
          ),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // brand + dates
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.alarm_on_rounded,
                        size: 17,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr('Gochano Life', 'গোছানো লাইফ'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // a week that crosses New Year has a long label: shrink it rather than overflow
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          weekRangeLabel(r),
                          style: const TextStyle(color: _dim, fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (name != null)
                  Text(
                    name!,
                    key: const ValueKey('report-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                Text(
                  tr('My week', 'আমার সপ্তাহ'),
                  style: const TextStyle(
                    color: AppColors.amber,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      n(r.done),
                      key: const ValueKey('report-done'),
                      style: const TextStyle(
                        fontSize: 64,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        tr(
                          r.done == 1 ? 'task done' : 'tasks done',
                          'টি কাজ শেষ',
                        ),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                if (r.previousWeekDone > 0 && change != 0)
                  Row(
                    children: [
                      Icon(
                        change > 0
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        size: 16,
                        color: _dim,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          change > 0
                              ? tr(
                                  '$change more than last week',
                                  'গত সপ্তাহের চেয়ে ${n(change)}টি বেশি',
                                )
                              : tr(
                                  '${-change} fewer than last week',
                                  'গত সপ্তাহের চেয়ে ${n(-change)}টি কম',
                                ),
                          key: const ValueKey('report-change'),
                          style: const TextStyle(color: _dim, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _stat(
                      tr('On time', 'সময়মতো'),
                      r.onTimeRate == null ? '—' : '${n(r.onTimeRate!)}%',
                    ),
                    const SizedBox(width: 8),
                    _stat(
                      tr('Streak', 'টানা'),
                      tr(
                        '${r.streak} day${r.streak == 1 ? '' : 's'}',
                        '${n(r.streak)} দিন',
                      ),
                    ),
                    const SizedBox(width: 8),
                    _stat(
                      tr('Best day', 'সেরা দিন'),
                      r.bestDay == null ? '—' : weekdayName(r.bestDay!),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // the 7 days
                SizedBox(
                  height: 78,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < r.perDay.length; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (r.perDay[i].count > 0)
                                  Text(
                                    n(r.perDay[i].count),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: _dim,
                                    ),
                                  ),
                                Container(
                                  height: maxCount == 0
                                      ? 4
                                      : 4 + 40 * r.perDay[i].count / maxCount,
                                  decoration: BoxDecoration(
                                    color: i == r.perDay.length - 1
                                        ? AppColors.amber
                                        : Colors.white.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                // one line, shrunk to the column: a long Bangla day name must not wrap and overflow
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    r.perDay[i].label,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: _dim,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // the card has a fixed size (it is shared as a picture): the closing lines take whatever room is
                // left at the bottom and shrink to fit it, so a long Bangla headline can never spill over the edge
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Align(
                      alignment: Alignment.bottomLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: SizedBox(
                          width: box.maxWidth,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reportHeadline(r),
                                key: const ValueKey('report-headline'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tr(
                                  'Gochano Life — Organised life, every day',
                                  'গোছানো লাইফ — গোছানো জীবন প্রতিদিন',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _dim,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: _dim)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    ),
  );
}
