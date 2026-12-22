// "নামাজের নিয়ম": how many rak'ahs each waqt has, and step-by-step rules (wudu, the farḍ, how to pray, witr,
// sajdah sahw, forbidden times). A step that names a dua links to it.

import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../models/ibadat.dart';
import '../theme.dart';
import '../widgets/islamic_icons.dart';
import 'ibadat_reading.dart';

/// [section]: a rule id ("wudu", "witr", …) to open and scroll to (from the Ibadat search).
void openIbadatRules(BuildContext context, {String? section}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IbadatRulesScreen(section: section),
      ),
    );

class IbadatRulesScreen extends StatefulWidget {
  const IbadatRulesScreen({super.key, this.section});

  /// The rule to show open and scrolled into view.
  final String? section;

  @override
  State<IbadatRulesScreen> createState() => _IbadatRulesScreenState();
}

class _IbadatRulesScreenState extends State<IbadatRulesScreen> {
  final _sectionKey = GlobalKey();
  bool _scrolled = false;

  void _scrollToSection() {
    if (_scrolled || widget.section == null) return;
    _scrolled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _sectionKey.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget caption(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
      child: Text(
        t.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: IslamicTitle(
          IslamicGlyph.rules,
          tr('How to pray', 'নামাজের নিয়ম'),
          color: AppColors.today(Theme.of(context).brightness),
        ),
      ),
      body: IbadatContentBuilder(
        builder: (context, c) {
          _scrollToSection();
          // a plain column (all of it is short) so a section further down can be scrolled to at once
          return SingleChildScrollView(
            key: const ValueKey('rules-list'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                caption(tr('Rak’ahs of each prayer', 'ওয়াক্ত অনুযায়ী রাকাত')),
                for (final w in c.rakats) _RakatCard(waqt: w, content: c),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 18),
                  child: Text(
                    tr(
                      'According to the Hanafi madhab. Farḍ is highlighted.',
                      'হানাফি মাজহাব অনুযায়ী। ফরজ রাকাত আলাদা রঙে দেখানো।',
                    ),
                    key: const ValueKey('rakat-footnote'),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                caption(tr('Step by step', 'ধাপে ধাপে')),
                for (final r in c.rules)
                  _RuleCard(
                    key: r.id == widget.section ? _sectionKey : null,
                    rule: r,
                    content: c,
                    initiallyOpen: r.id == widget.section,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _RakatCard extends StatelessWidget {
  const _RakatCard({required this.waqt, required this.content});
  final RakatWaqt waqt;
  final IbadatContent content;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final accent = AppColors.today(b);
    return Container(
      key: ValueKey('rakat-${waqt.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  waqt.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tr('${waqt.total} rak’ahs', 'মোট ${n(waqt.total)} রাকাত'),
                key: ValueKey('rakat-total-${waqt.id}'),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final p in waqt.parts)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: p.isFard
                  ? BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    )
                  : null,
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      n(p.count),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.isFard ? accent : null,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      content.kindName(p.kind),
                      style: TextStyle(
                        fontWeight: p.isFard
                            ? FontWeight.w800
                            : FontWeight.w500,
                        color: p.isFard ? accent : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _RuleCard extends StatefulWidget {
  const _RuleCard({
    super.key,
    required this.rule,
    required this.content,
    this.initiallyOpen = false,
  });
  final RuleSection rule;
  final IbadatContent content;
  final bool initiallyOpen;

  @override
  State<_RuleCard> createState() => _RuleCardState();
}

class _RuleCardState extends State<_RuleCard> {
  late bool _open = widget.initiallyOpen;

  Widget _links(RuleLine l, String keyBase) {
    if (l.links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final id in l.links)
            if (widget.content.item(id) != null)
              ActionChip(
                key: ValueKey('$keyBase-$id'),
                avatar: IslamicIcon(
                  widget.content.item(id)!.category.icon,
                  size: 16,
                ),
                label: Text(widget.content.item(id)!.title),
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    openIbadatItemById(context, widget.content, id),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rule;
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final accent = AppColors.today(b);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('rule-${r.id}'),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.title,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          tr(
                            '${r.steps.length} steps',
                            '${n(r.steps.length)}টি ধাপ',
                          ),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more_rounded),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    key: ValueKey('rule-body-${r.id}'),
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < r.steps.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    n(i + 1),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.steps[i].text,
                                        style: const TextStyle(height: 1.5),
                                      ),
                                      _links(
                                        r.steps[i],
                                        'rule-link-${r.id}-$i',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        for (var i = 0; i < r.notes.length; i++)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 18,
                                  color: AppColors.warn(b),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.notes[i].text,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          height: 1.45,
                                        ),
                                      ),
                                      _links(
                                        r.notes[i],
                                        'rule-note-link-${r.id}-$i',
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
