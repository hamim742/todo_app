import 'package:material_ui/material_ui.dart' show IconData, Icons;

import '../l10n/lang.dart';
import '../models/models.dart';
import 'completed_stats.dart';

/// Badge system: earned from how the user finishes tasks (streaks, punctuality, volume, special feats).
/// Everything is derived from the completed tasks, so it works offline and needs no server support.
/// [AppState] remembers which badges were earned, so deleting old tasks never takes a badge away.

enum BadgeTier { bronze, silver, gold, platinum, diamond }

enum BadgeCategory { streak, onTime, volume, special }

enum BadgeMetric {
  /// Longest run of consecutive days with at least one finished task.
  bestStreak,

  /// Tasks finished on or before their deadline.
  onTimeTotal,

  /// Longest run of tasks in a row finished on time.
  onTimeRun,

  /// Days with at least [perfectDayMin] tasks, all finished on time.
  perfectDays,

  /// All finished tasks.
  doneTotal,

  /// Tasks finished at least [aheadMinutes] before the deadline.
  aheadTotal,

  /// Most tasks finished in a single day.
  bestDay,
}

const perfectDayMin = 3;
const aheadMinutes = 30;

class BadgeDef {
  const BadgeDef(
    this.id,
    this.category,
    this.metric,
    this.target,
    this.tier,
    this.icon,
    this._en,
    this._bn,
  );

  final String id;
  final BadgeCategory category;
  final BadgeMetric metric;
  final int target;
  final BadgeTier tier;
  final IconData icon;
  final String _en, _bn;

  String get title => tr(_en, _bn);

  /// What the user has to do, in one sentence.
  String get description => switch (metric) {
    BadgeMetric.bestStreak => tr(
      'Finish at least one task every day for $target days in a row.',
      'টানা ${n(target)} দিন প্রতিদিন অন্তত একটি কাজ শেষ করুন।',
    ),
    BadgeMetric.onTimeTotal => tr(
      'Finish $target tasks on time.',
      '${n(target)}টি কাজ সময়মতো শেষ করুন।',
    ),
    BadgeMetric.onTimeRun => tr(
      'Finish $target tasks in a row without missing a deadline.',
      'ডেডলাইন না পেরিয়ে পরপর ${n(target)}টি কাজ শেষ করুন।',
    ),
    BadgeMetric.perfectDays =>
      target == 1
          ? tr(
              'Finish $perfectDayMin or more tasks in one day, all on time.',
              'এক দিনে ${n(perfectDayMin)}টি বা বেশি কাজ শেষ করুন, সবগুলো সময়মতো।',
            )
          : tr(
              'Have $target perfect days: $perfectDayMin or more tasks, all on time.',
              '${n(target)}টি নিখুঁত দিন পান: ${n(perfectDayMin)}টি বা বেশি কাজ, সবগুলো সময়মতো।',
            ),
    BadgeMetric.doneTotal =>
      target == 1
          ? tr('Finish your first task.', 'আপনার প্রথম কাজটি শেষ করুন।')
          : tr(
              'Finish $target tasks in total.',
              'মোট ${n(target)}টি কাজ শেষ করুন।',
            ),
    BadgeMetric.aheadTotal => tr(
      'Finish $target tasks at least $aheadMinutes minutes before the deadline.',
      '${n(target)}টি কাজ ডেডলাইনের অন্তত ${n(aheadMinutes)} মিনিট আগে শেষ করুন।',
    ),
    BadgeMetric.bestDay => tr(
      'Finish $target tasks in a single day.',
      'এক দিনে ${n(target)}টি কাজ শেষ করুন।',
    ),
  };
}

// The catalogue. Order inside a category = order shown on the page.
const kBadges = <BadgeDef>[
  // ---- streak
  BadgeDef(
    'streak-3',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    3,
    BadgeTier.bronze,
    Icons.local_fire_department_rounded,
    '3-day streak',
    '৩ দিনের ধারা',
  ),
  BadgeDef(
    'streak-7',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    7,
    BadgeTier.silver,
    Icons.local_fire_department_rounded,
    'One week strong',
    'এক সপ্তাহ অবিচল',
  ),
  BadgeDef(
    'streak-14',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    14,
    BadgeTier.gold,
    Icons.whatshot_rounded,
    'Fortnight fighter',
    'দুই সপ্তাহের যোদ্ধা',
  ),
  BadgeDef(
    'streak-30',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    30,
    BadgeTier.platinum,
    Icons.calendar_month_rounded,
    'Monthly master',
    'এক মাসের ধারাবাহিকতা',
  ),
  BadgeDef(
    'streak-60',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    60,
    BadgeTier.platinum,
    Icons.shield_moon_rounded,
    'Unshakable',
    'দুই মাসের অটল',
  ),
  BadgeDef(
    'streak-100',
    BadgeCategory.streak,
    BadgeMetric.bestStreak,
    100,
    BadgeTier.diamond,
    Icons.diamond_rounded,
    '100-day legend',
    'শতদিনের কিংবদন্তি',
  ),
  // ---- punctuality
  BadgeDef(
    'ontime-10',
    BadgeCategory.onTime,
    BadgeMetric.onTimeTotal,
    10,
    BadgeTier.bronze,
    Icons.schedule_rounded,
    'Punctual',
    'সময়ের বন্ধু',
  ),
  BadgeDef(
    'ontime-50',
    BadgeCategory.onTime,
    BadgeMetric.onTimeTotal,
    50,
    BadgeTier.silver,
    Icons.alarm_on_rounded,
    'Time keeper',
    'সময়রক্ষক',
  ),
  BadgeDef(
    'ontime-200',
    BadgeCategory.onTime,
    BadgeMetric.onTimeTotal,
    200,
    BadgeTier.gold,
    Icons.hourglass_bottom_rounded,
    'Master of time',
    'সময়ের রাজা',
  ),
  BadgeDef(
    'ontime-500',
    BadgeCategory.onTime,
    BadgeMetric.onTimeTotal,
    500,
    BadgeTier.diamond,
    Icons.timer_rounded,
    'Clockwork',
    'ঘড়ির কাঁটা',
  ),
  BadgeDef(
    'run-5',
    BadgeCategory.onTime,
    BadgeMetric.onTimeRun,
    5,
    BadgeTier.bronze,
    Icons.bolt_rounded,
    'On a roll',
    'টানা ৫ সময়মতো',
  ),
  BadgeDef(
    'run-15',
    BadgeCategory.onTime,
    BadgeMetric.onTimeRun,
    15,
    BadgeTier.silver,
    Icons.bolt_rounded,
    'Rhythm',
    'ছন্দে আছি',
  ),
  BadgeDef(
    'run-30',
    BadgeCategory.onTime,
    BadgeMetric.onTimeRun,
    30,
    BadgeTier.gold,
    Icons.verified_rounded,
    'Flawless run',
    'নিখুঁত ধারা',
  ),
  // ---- volume
  BadgeDef(
    'done-1',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    1,
    BadgeTier.bronze,
    Icons.flag_rounded,
    'First step',
    'প্রথম পদক্ষেপ',
  ),
  BadgeDef(
    'done-10',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    10,
    BadgeTier.bronze,
    Icons.check_circle_rounded,
    'Getting going',
    'শুরুটা ভালো',
  ),
  BadgeDef(
    'done-50',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    50,
    BadgeTier.silver,
    Icons.task_alt_rounded,
    'Doer',
    'কাজের মানুষ',
  ),
  BadgeDef(
    'done-100',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    100,
    BadgeTier.gold,
    Icons.military_tech_rounded,
    'Centurion',
    'শতকের ক্লাব',
  ),
  BadgeDef(
    'done-500',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    500,
    BadgeTier.platinum,
    Icons.workspace_premium_rounded,
    'Five hundred',
    'পাঁচশোর গর্ব',
  ),
  BadgeDef(
    'done-1000',
    BadgeCategory.volume,
    BadgeMetric.doneTotal,
    1000,
    BadgeTier.diamond,
    Icons.emoji_events_rounded,
    'Thousand club',
    'হাজারী ক্লাব',
  ),
  // ---- special
  BadgeDef(
    'perfect-1',
    BadgeCategory.special,
    BadgeMetric.perfectDays,
    1,
    BadgeTier.bronze,
    Icons.stars_rounded,
    'Perfect day',
    'নিখুঁত দিন',
  ),
  BadgeDef(
    'perfect-10',
    BadgeCategory.special,
    BadgeMetric.perfectDays,
    10,
    BadgeTier.gold,
    Icons.auto_awesome_rounded,
    'Ten perfect days',
    'দশ নিখুঁত দিন',
  ),
  BadgeDef(
    'ahead-10',
    BadgeCategory.special,
    BadgeMetric.aheadTotal,
    10,
    BadgeTier.silver,
    Icons.wb_sunny_rounded,
    'Ahead of the game',
    'এগিয়ে থাকা',
  ),
  BadgeDef(
    'ahead-50',
    BadgeCategory.special,
    BadgeMetric.aheadTotal,
    50,
    BadgeTier.platinum,
    Icons.rocket_launch_rounded,
    'Early bird',
    'আগেভাগের পাখি',
  ),
  BadgeDef(
    'day-5',
    BadgeCategory.special,
    BadgeMetric.bestDay,
    5,
    BadgeTier.bronze,
    Icons.trending_up_rounded,
    'Busy day',
    'ব্যস্ত দিন',
  ),
  BadgeDef(
    'day-10',
    BadgeCategory.special,
    BadgeMetric.bestDay,
    10,
    BadgeTier.gold,
    Icons.flash_on_rounded,
    'Power day',
    'ঝড়ের গতি',
  ),
];

String categoryTitle(BadgeCategory c) => switch (c) {
  BadgeCategory.streak => tr('Streaks', 'টানা ধারা'),
  BadgeCategory.onTime => tr('Punctuality', 'সময়ানুবর্তিতা'),
  BadgeCategory.volume => tr('Milestones', 'মাইলফলক'),
  BadgeCategory.special => tr('Special', 'বিশেষ'),
};

String tierName(BadgeTier t) => switch (t) {
  BadgeTier.bronze => tr('Bronze', 'ব্রোঞ্জ'),
  BadgeTier.silver => tr('Silver', 'সিলভার'),
  BadgeTier.gold => tr('Gold', 'গোল্ড'),
  BadgeTier.platinum => tr('Platinum', 'প্লাটিনাম'),
  BadgeTier.diamond => tr('Diamond', 'ডায়মন্ড'),
};

/// One badge with the user's progress towards it.
class BadgeStatus {
  const BadgeStatus(this.def, this.current, this.earned, this.earnedAt);
  final BadgeDef def;
  final int current; // value of the metric (may exceed the target)
  final bool earned;
  final DateTime? earnedAt;

  /// 0..1 progress for the bar.
  double get progress => earned ? 1 : (current / def.target).clamp(0.0, 1.0);
}

class BadgeReport {
  const BadgeReport({
    required this.items,
    required this.currentStreak,
    required this.bestStreak,
    required this.metrics,
  });
  final List<BadgeStatus> items;
  final int currentStreak, bestStreak;
  final Map<BadgeMetric, int> metrics;

  List<BadgeStatus> get earned => items.where((b) => b.earned).toList();
  int get earnedCount => items.where((b) => b.earned).length;
  int get total => items.length;

  /// The best earned badge of each category (highest tier, then the largest target): the strip on the profile.
  List<BadgeStatus> get highlights {
    final out = <BadgeStatus>[];
    for (final c in BadgeCategory.values) {
      final mine = items.where((b) => b.earned && b.def.category == c).toList()
        ..sort((a, b) {
          final t = b.def.tier.index.compareTo(a.def.tier.index);
          return t != 0 ? t : b.def.target.compareTo(a.def.target);
        });
      if (mine.isNotEmpty) out.add(mine.first);
    }
    return out;
  }

  /// The unearned badge closest to being earned: "next goal".
  BadgeStatus? get next {
    final open = items.where((b) => !b.earned).toList()
      ..sort((a, b) => b.progress.compareTo(a.progress));
    return open.isEmpty ? null : open.first;
  }
}

int _key(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

/// The numbers behind every badge, from the finished tasks.
Map<BadgeMetric, int> computeBadgeMetrics(List<Task> tasks) {
  final done = tasks.where((t) => t.completed).toList()
    ..sort((a, b) => completionTime(a).compareTo(completionTime(b)));

  final perDay = <int, int>{};
  final lateDays = <int>{};
  var onTime = 0, ahead = 0, run = 0, bestRun = 0;
  final dayOf = <int, DateTime>{};
  for (final t in done) {
    final at = completionTime(t);
    final k = _key(at);
    dayOf[k] = DateTime(at.year, at.month, at.day);
    perDay.update(k, (v) => v + 1, ifAbsent: () => 1);
    if (isOnTime(t)) {
      onTime++;
      run++;
      if (run > bestRun) bestRun = run;
      if (t.completedAt != null &&
          !t.completedAt!.isAfter(
            t.dueAt.subtract(const Duration(minutes: aheadMinutes)),
          )) {
        ahead++;
      }
    } else {
      run = 0;
      lateDays.add(k);
    }
  }

  // best streak of consecutive calendar days (DST-safe: calendar arithmetic)
  final days = dayOf.values.toList()..sort();
  var best = 0, cur = 0;
  DateTime? prev;
  for (final d in days) {
    if (prev != null && DateTime(prev.year, prev.month, prev.day + 1) == d) {
      cur++;
    } else {
      cur = 1;
    }
    if (cur > best) best = cur;
    prev = d;
  }

  return {
    BadgeMetric.bestStreak: best,
    BadgeMetric.onTimeTotal: onTime,
    BadgeMetric.onTimeRun: bestRun,
    BadgeMetric.perfectDays: perDay.entries
        .where((e) => e.value >= perfectDayMin && !lateDays.contains(e.key))
        .length,
    BadgeMetric.doneTotal: done.length,
    BadgeMetric.aheadTotal: ahead,
    BadgeMetric.bestDay: perDay.values.fold<int>(0, (m, v) => v > m ? v : m),
  };
}

/// [earnedBefore] = badges the phone already remembers (id → when): once earned, always earned.
BadgeReport computeBadges(
  List<Task> tasks,
  DateTime now, {
  Map<String, DateTime> earnedBefore = const {},
}) {
  final m = computeBadgeMetrics(tasks);
  final stats = computeStats(tasks, now);
  return BadgeReport(
    items: [
      for (final d in kBadges)
        () {
          final cur = m[d.metric] ?? 0;
          final earned = cur >= d.target || earnedBefore.containsKey(d.id);
          return BadgeStatus(
            d,
            cur,
            earned,
            earned ? (earnedBefore[d.id] ?? now) : null,
          );
        }(),
    ],
    currentStreak: stats.streak,
    bestStreak: m[BadgeMetric.bestStreak] ?? 0,
    metrics: m,
  );
}
