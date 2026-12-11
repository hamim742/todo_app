import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart';
import '../theme.dart';
import '../utils/badges.dart';

void openBadges(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const BadgesScreen()));

// ---------------------------------------------------------------- medal
(Color, Color) _tierColors(BadgeTier t) => switch (t) {
  BadgeTier.bronze => (const Color(0xFFE9A867), const Color(0xFFB4672A)),
  BadgeTier.silver => (const Color(0xFFE4EAF0), const Color(0xFF8795A6)),
  BadgeTier.gold => (const Color(0xFFFFDB6E), const Color(0xFFD9930B)),
  BadgeTier.platinum => (const Color(0xFFA8E6F5), const Color(0xFF2E8FB5)),
  BadgeTier.diamond => (const Color(0xFFC9B8FF), const Color(0xFF6D4AE0)),
};

/// A round medal: tier-coloured rim and glow when earned, a quiet grey disc while locked.
class BadgeMedal extends StatelessWidget {
  const BadgeMedal({
    super.key,
    required this.icon,
    required this.tier,
    required this.earned,
    this.size = 64,
  });
  final IconData icon;
  final BadgeTier tier;
  final bool earned;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (light, deep) = _tierColors(tier);
    final lockedA = dark ? const Color(0xFF2A3B57) : const Color(0xFFE3EAF1);
    final lockedB = dark ? const Color(0xFF1E2D47) : const Color(0xFFCBD6E1);
    final rim = size * 0.09;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: earned ? [light, deep] : [lockedA, lockedB],
        ),
        boxShadow: earned
            ? [
                BoxShadow(
                  color: deep.withValues(alpha: 0.38),
                  blurRadius: size * 0.28,
                  offset: Offset(0, size * 0.09),
                ),
              ]
            : null,
      ),
      padding: EdgeInsets.all(rim),
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: earned
              ? LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(light, Colors.white, 0.25)!,
                    Color.lerp(deep, light, 0.35)!,
                  ],
                )
              : null,
          color: earned
              ? null
              : (dark ? const Color(0xFF14213A) : Colors.white),
        ),
        child: Center(
          child: Icon(
            earned ? icon : Icons.lock_rounded,
            size: size * (earned ? 0.46 : 0.34),
            color: earned
                ? Colors.white
                : (dark ? const Color(0xFF5E7390) : const Color(0xFF9DB0C3)),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- profile / completed-page strip
/// "My badges": the best badge of each kind + the count; taps through to the full page.
class BadgesStrip extends StatelessWidget {
  const BadgesStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final r = appState.badgeReport;
        final hi = r.highlights;
        final next = r.next;
        return Material(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            key: const ValueKey('open-badges'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => openBadges(context),
            child: Ink(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.military_tech_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('My badges', 'আমার ব্যাজ'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.blue.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${n(r.earnedCount)}/${n(r.total)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (hi.isEmpty)
                    Row(
                      children: [
                        if (next != null)
                          BadgeMedal(
                            icon: next.def.icon,
                            tier: next.def.tier,
                            earned: false,
                            size: 48,
                          ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tr(
                              'Finish a task to earn your first badge.',
                              'একটি কাজ শেষ করে আপনার প্রথম ব্যাজ জিতুন।',
                            ),
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.35,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final b in hi)
                            Padding(
                              padding: const EdgeInsets.only(right: 14),
                              child: BadgeMedal(
                                icon: b.def.icon,
                                tier: b.def.tier,
                                earned: true,
                                size: 52,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (next != null && hi.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Next: ${next.def.title} · ${next.current}/${next.def.target}',
                        'পরেরটি: ${next.def.title} · ${n(next.current)}/${n(next.def.target)}',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: next.progress,
                        minHeight: 6,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- full page
class BadgesScreen extends StatelessWidget {
  const BadgesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Badges', 'ব্যাজ'))),
    body: ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final r = appState.badgeReport;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _Summary(report: r),
            for (final c in BadgeCategory.values) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
                child: Text(
                  categoryTitle(c),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              GridView.count(
                shrinkWrap: true,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 10,
                childAspectRatio: 0.74,
                children: [
                  for (final b in r.items.where((b) => b.def.category == c))
                    _Tile(status: b),
                ],
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.report});
  final BadgeReport report;

  @override
  Widget build(BuildContext context) {
    final next = report.next;
    final white70 = Colors.white.withValues(alpha: 0.85);
    Widget stat(IconData icon, String value, String label) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: const Color(0xFFFFD166)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: white70, fontSize: 11.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withValues(alpha: 0.28),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: n(report.earnedCount),
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
                TextSpan(
                  text: tr(
                    ' of ${report.total} badges earned',
                    ' / ${n(report.total)} ব্যাজ অর্জিত',
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: report.total == 0 ? 0 : report.earnedCount / report.total,
              minHeight: 8,
              color: Colors.white,
              backgroundColor: Colors.white.withValues(alpha: 0.22),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              stat(
                Icons.local_fire_department_rounded,
                tr(
                  '${report.currentStreak} days',
                  '${n(report.currentStreak)} দিন',
                ),
                tr('Current streak', 'চলমান ধারা'),
              ),
              const SizedBox(width: 10),
              stat(
                Icons.emoji_events_rounded,
                tr('${report.bestStreak} days', '${n(report.bestStreak)} দিন'),
                tr('Best streak', 'সেরা ধারা'),
              ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 14),
            Text(
              tr(
                'Next: ${next.def.title} — ${next.current} / ${next.def.target}',
                'পরের লক্ষ্য: ${next.def.title} — ${n(next.current)} / ${n(next.def.target)}',
              ),
              style: TextStyle(color: white70, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.status});
  final BadgeStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final d = status.def;
    return InkWell(
      key: ValueKey('badge-${d.id}'),
      borderRadius: BorderRadius.circular(18),
      onTap: () => _showDetail(context, status),
      child: Ink(
        padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Column(
          children: [
            BadgeMedal(
              icon: d.icon,
              tier: d.tier,
              earned: status.earned,
              size: 58,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Text(
                d.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: status.earned
                      ? scheme.onSurface
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
            if (!status.earned) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: status.progress,
                  minHeight: 4,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${n(status.current)}/${n(d.target)}',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ] else
              Text(
                tierName(d.tier),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: _tierColors(d.tier).$2,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void _showDetail(BuildContext context, BadgeStatus s) {
  final scheme = Theme.of(context).colorScheme;
  final d = s.def;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BadgeMedal(icon: d.icon, tier: d.tier, earned: s.earned, size: 96),
          const SizedBox(height: 14),
          Text(
            d.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            '${tierName(d.tier)} · ${categoryTitle(d.category)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _tierColors(d.tier).$2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            d.description,
            textAlign: TextAlign.center,
            style: TextStyle(
              height: 1.4,
              color: scheme.onSurfaceVariant,
              fontSize: 14.5,
            ),
          ),
          const SizedBox(height: 16),
          if (s.earned)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: AppColors.done(Theme.of(context).brightness),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    s.earnedAt == null
                        ? tr('Earned', 'অর্জিত')
                        : tr(
                            'Earned on ${s.earnedAt!.day}/${s.earnedAt!.month}/${s.earnedAt!.year}',
                            '${n(s.earnedAt!.day)}/${n(s.earnedAt!.month)}/${n(s.earnedAt!.year)} তারিখে অর্জিত',
                          ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            )
          else ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: s.progress,
                minHeight: 8,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                '${s.current} of ${d.target} — ${d.target - s.current} to go',
                '${n(s.current)} / ${n(d.target)} — আর ${n(d.target - s.current)} বাকি',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    ),
  );
}
