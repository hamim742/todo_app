// Reading the Ibadat texts: a category's list, search across everything, favourites, and the swipeable detail
// page (big Arabic, pronunciation, meaning, when to say it) with its reading settings.

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart' show showToast;
import '../models/ibadat.dart';
import '../services/app_links.dart' show openExternal, shareText;
import '../services/ibadat_store.dart';
import '../theme.dart';
import '../utils/dates.dart' show fullDate;
import '../widgets/common.dart';
import '../widgets/islamic_icons.dart';
import 'ibadat_names_screen.dart' show showNameSheet;
import 'ibadat_rules_screen.dart';
import 'tasbih_screen.dart' show openTasbih;

/// Waits for ibadat.json once, then builds with it. (No spinner: the file is local and parsed in a moment.)
class IbadatContentBuilder extends StatefulWidget {
  const IbadatContentBuilder({super.key, required this.builder});
  final Widget Function(BuildContext context, IbadatContent content) builder;

  @override
  State<IbadatContentBuilder> createState() => _IbadatContentBuilderState();
}

class _IbadatContentBuilderState extends State<IbadatContentBuilder> {
  IbadatContent? _content = IbadatContent.loaded;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (_content == null) _load();
  }

  Future<void> _load() async {
    try {
      final c = await IbadatContent.ensure();
      if (mounted) setState(() => _content = c);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _content;
    if (c != null) return widget.builder(context, c);
    if (_failed) {
      return EmptyState(
        icon: Icons.menu_book_rounded,
        title: tr("Couldn't open the texts", 'লেখাগুলো খোলা যায়নি'),
        message: tr('Please restart the app.', 'অ্যাপটি বন্ধ করে আবার খুলুন।'),
      );
    }
    return const SizedBox(height: 120);
  }
}

/// Arabic, right to left, with room between the lines for the vowel marks.
class ArabicText extends StatelessWidget {
  const ArabicText(
    this.text, {
    super.key,
    this.size = IbadatStore.kDefaultArabic,
    this.maxLines,
    this.color,
    this.align = TextAlign.start,
  });
  final String text;
  final double size;
  final int? maxLines;
  final Color? color;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Text(
      text,
      textAlign: align,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      locale: const Locale('ar'),
      style: TextStyle(
        fontSize: size,
        height: 1.9,
        color: color,
        fontFamilyFallback: const [
          'Noto Naskh Arabic',
          'Noto Sans Arabic',
          'Geeza Pro',
          'Arial',
        ],
      ),
    ),
  );
}

void openIbadatList(BuildContext context, IbadatCategory category) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IbadatListScreen(category: category),
      ),
    );

void openIbadatFavourites(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const IbadatListScreen()));

void openIbadatSearch(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const IbadatSearchScreen()));

/// The detail pager over [items], starting at [index].
void openIbadatDetail(
  BuildContext context,
  List<IbadatItem> items,
  int index, {
  String? title,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        IbadatDetailScreen(items: items, initialIndex: index, title: title),
  ),
);

/// Opens [id] among the rest of its category, so a swipe moves on to its neighbours.
void openIbadatItemById(
  BuildContext context,
  IbadatContent content,
  String id,
) {
  final it = content.item(id);
  if (it == null) return;
  final list = content.itemsOf(it.category);
  openIbadatDetail(context, list, list.indexOf(it));
}

/// One category, or (no [category]) the favourites.
class IbadatListScreen extends StatelessWidget {
  const IbadatListScreen({super.key, this.category, this.store});
  final IbadatCategory? category;
  final IbadatStore? store;

  @override
  Widget build(BuildContext context) {
    final s = store ?? IbadatStore.instance;
    s.ensureLoaded();
    final title = category?.title ?? tr('Favourites', 'প্রিয়');
    return Scaffold(
      appBar: AppBar(
        title: IslamicTitle(
          category?.icon ?? IslamicGlyph.favourites,
          title,
          color: AppColors.today(Theme.of(context).brightness),
        ),
        actions: [
          IconButton(
            key: const ValueKey('ibadat-open-search'),
            tooltip: tr('Search', 'খুঁজুন'),
            icon: const Icon(Icons.search_rounded),
            onPressed: () => openIbadatSearch(context),
          ),
        ],
      ),
      body: IbadatContentBuilder(
        builder: (context, c) => ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            final items = category != null
                ? c.itemsOf(category!)
                : [
                    for (final id in s.favourites.reversed)
                      if (c.item(id) != null) c.item(id)!,
                  ];
            if (items.isEmpty) {
              return ListView(
                children: [
                  EmptyState(
                    icon: Icons.star_outline_rounded,
                    title: tr('No favourites yet', 'এখনও কিছু প্রিয়তে নেই'),
                    message: tr(
                      'Tap ☆ on a dua or surah to keep it here.',
                      'কোনো দোয়া বা সূরার ☆ চাপলে এখানে থাকবে।',
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              key: const ValueKey('ibadat-list'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: items.length,
              itemBuilder: (context, i) => IbadatItemCard(
                item: items[i],
                number: i + 1,
                store: s,
                showCategory: category == null,
                onTap: () => openIbadatDetail(context, items, i, title: title),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A list row: number, title, the first line of the pronunciation, and the favourite star.
class IbadatItemCard extends StatelessWidget {
  const IbadatItemCard({
    super.key,
    required this.item,
    required this.store,
    required this.onTap,
    this.number,
    this.showCategory = false,
  });
  final IbadatItem item;
  final IbadatStore store;
  final VoidCallback onTap;
  final int? number;
  final bool showCategory;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final fav = store.isFavourite(item.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('ibadat-item-${item.id}'),
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.today(b).withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: number == null
                      ? IslamicIcon(
                          item.category.icon,
                          size: 20,
                          color: AppColors.today(b),
                        )
                      : Text(
                          n(number!),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.today(b),
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showCategory)
                        Text(
                          item.category.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.tomorrow(b),
                          ),
                        ),
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.pronPreview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('fav-${item.id}'),
                  tooltip: fav
                      ? tr('Remove from favourites', 'প্রিয় থেকে সরান')
                      : tr('Add to favourites', 'প্রিয়তে রাখুন'),
                  icon: Icon(
                    fav ? Icons.star_rounded : Icons.star_outline_rounded,
                    color: fav ? AppColors.warn(b) : scheme.onSurfaceVariant,
                  ),
                  onPressed: () => store.toggleFavourite(item.id),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Search every kalima, dua, surah and the 99 names by Bangla or English title, pronunciation or meaning.
class IbadatSearchScreen extends StatefulWidget {
  const IbadatSearchScreen({super.key, this.store});
  final IbadatStore? store;

  @override
  State<IbadatSearchScreen> createState() => _IbadatSearchScreenState();
}

class _IbadatSearchScreenState extends State<IbadatSearchScreen> {
  final _q = TextEditingController();
  late final IbadatStore _store = widget.store ?? IbadatStore.instance;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const ValueKey('ibadat-search-field'),
          controller: _q,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: tr('Search duas, surahs…', 'দোয়া, সূরা খুঁজুন…'),
            border: InputBorder.none,
            filled: false,
          ),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(
              key: const ValueKey('ibadat-search-clear'),
              tooltip: tr('Clear', 'মুছুন'),
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(_q.clear),
            ),
        ],
      ),
      body: IbadatContentBuilder(
        builder: (context, c) => ListenableBuilder(
          listenable: _store,
          builder: (context, _) {
            final q = _q.text.trim();
            if (q.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    tr(
                      'Type a name, a word of the pronunciation or of the meaning.',
                      'নাম, উচ্চারণের বা অর্থের কোনো শব্দ লিখুন।',
                    ),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in [
                        tr('sleep', 'ঘুম'),
                        tr('Thana', 'সানা'),
                        tr('Kursi', 'কুরসি'),
                        tr('travel', 'সফর'),
                        tr('Qunut', 'কুনুত'),
                        tr('Sayyidul Istighfar', 'সাইয়্যিদুল ইস্তিগফার'),
                        tr('Rahman', 'রাহমান'),
                      ])
                        ActionChip(
                          label: Text(s),
                          onPressed: () => setState(() => _q.text = s),
                        ),
                    ],
                  ),
                ],
              );
            }
            final hits = c.search(q);
            final rules = c.searchRules(q);
            final names = c.searchNames(q);
            if (hits.isEmpty && rules.isEmpty && names.isEmpty) {
              return ListView(
                children: [
                  EmptyState(
                    icon: Icons.search_off_rounded,
                    title: tr('Nothing found', 'কিছু পাওয়া যায়নি'),
                    message: tr(
                      'Try another word, in Bangla or English.',
                      'অন্য কোনো শব্দ লিখে দেখুন — বাংলা বা ইংরেজিতে।',
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              key: const ValueKey('ibadat-search-results'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: rules.length + hits.length + names.length,
              itemBuilder: (context, i) {
                // the rules (অজু, বিতর, সিজদায়ে সাহু…) first: they are what a short word like "oju" means
                if (i < rules.length) return _RuleHit(rule: rules[i]);
                // the 99 names last: "rahman" is first of all a word of Bismillah
                if (i >= rules.length + hits.length) {
                  return _NameHit(name: names[i - rules.length - hits.length]);
                }
                final j = i - rules.length;
                return IbadatItemCard(
                  item: hits[j],
                  store: _store,
                  showCategory: true,
                  onTap: () => openIbadatDetail(
                    context,
                    hits,
                    j,
                    title: tr('Search', 'খোঁজ'),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// One item per page; swipe for the next one of the same list.
/// The review status line under the Ibadat hub and every dua: "awaiting a scholar's review" until
/// `meta.reviewed_by` + `meta.reviewed_on` are set, then who checked it and when.
String ibadatReviewText(IbadatContent c) {
  if (!c.reviewed) {
    return tr(
      'This section is awaiting review by a scholar — please check with a scholar if unsure.',
      'এই অংশের আরবি ও অর্থ এখনো আলেমের যাচাইয়ের অপেক্ষায় — সন্দেহ হলে কোনো আলেমের কাছে মিলিয়ে নিন।',
    );
  }
  final d = DateTime.tryParse(c.reviewedOn!);
  final date = d == null ? c.reviewedOn! : fullDate(d);
  return tr(
    'Reviewed by ${c.reviewedBy}, $date',
    'যাচাই করেছেন: ${c.reviewedBy}, $date',
  );
}

/// [ibadatReviewText] with a small shield, in the quiet footer style.
class IbadatReviewNote extends StatelessWidget {
  const IbadatReviewNote({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => IbadatContentBuilder(
    builder: (context, c) {
      final color = Theme.of(context).colorScheme.onSurfaceVariant;
      return Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                c.reviewed
                    ? Icons.verified_user_rounded
                    : Icons.shield_outlined,
                size: 15,
                color: color,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                ibadatReviewText(c),
                key: const ValueKey('ibadat-review-note'),
                style: TextStyle(fontSize: 12.5, height: 1.45, color: color),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class IbadatDetailScreen extends StatefulWidget {
  const IbadatDetailScreen({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.title,
    this.store,
  });
  final List<IbadatItem> items;
  final int initialIndex;
  final String? title;
  final IbadatStore? store;

  @override
  State<IbadatDetailScreen> createState() => _IbadatDetailScreenState();
}

class _IbadatDetailScreenState extends State<IbadatDetailScreen> {
  late final IbadatStore _store = widget.store ?? IbadatStore.instance;
  late int _index = widget.initialIndex.clamp(0, widget.items.length - 1);
  late final PageController _pager = PageController(initialPage: _index);

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  IbadatItem get _item => widget.items[_index];

  void _go(int delta) {
    final i = _index + delta;
    if (i < 0 || i >= widget.items.length) return;
    _pager.animateToPage(
      i,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final fav = _store.isFavourite(_item.id);
        return Scaffold(
          appBar: AppBar(
            title: IslamicTitle(
              _item.category.icon,
              widget.title ?? _item.category.title,
              color: AppColors.today(b),
            ),
            actions: [
              IconButton(
                key: const ValueKey('reading-settings'),
                tooltip: tr('Reading settings', 'পড়ার সেটিংস'),
                icon: const Icon(Icons.text_fields_rounded),
                onPressed: () => showReadingSettings(context, _store),
              ),
              IconButton(
                key: const ValueKey('detail-fav'),
                tooltip: fav
                    ? tr('Remove from favourites', 'প্রিয় থেকে সরান')
                    : tr('Add to favourites', 'প্রিয়তে রাখুন'),
                icon: Icon(
                  fav ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: fav ? AppColors.warn(b) : null,
                ),
                onPressed: () async {
                  final on = await _store.toggleFavourite(_item.id);
                  showToast(
                    on
                        ? tr('Added to favourites', 'প্রিয়তে রাখা হলো')
                        : tr(
                            'Removed from favourites',
                            'প্রিয় থেকে সরানো হলো',
                          ),
                  );
                },
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  key: const ValueKey('ibadat-pager'),
                  controller: _pager,
                  itemCount: widget.items.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) =>
                      _ItemPage(item: widget.items[i], store: _store),
                ),
              ),
              if (widget.items.length > 1)
                SafeArea(
                  top: false,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          key: const ValueKey('detail-prev'),
                          tooltip: tr('Previous', 'আগেরটি'),
                          onPressed: _index > 0 ? () => _go(-1) : null,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: Text(
                            '${n(_index + 1)} / ${n(widget.items.length)}',
                            key: const ValueKey('detail-position'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('detail-next'),
                          tooltip: tr('Next', 'পরেরটি'),
                          onPressed: _index < widget.items.length - 1
                              ? () => _go(1)
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ItemPage extends StatelessWidget {
  const _ItemPage({required this.item, required this.store});
  final IbadatItem item;
  final IbadatStore store;

  Widget _label(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final when = item.when;
    final (pillBg, pillFg) = AppColors.softPill(b);
    return ListView(
      key: ValueKey('ibadat-page-${item.id}'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        Text(
          item.title,
          key: ValueKey('detail-title-${item.id}'),
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
        ),
        if (item.repeat != null) ...[
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              key: ValueKey('detail-repeat-${item.id}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                tr(
                  'Say ${item.repeat} times (at least)',
                  'কমপক্ষে ${n(item.repeat!)} বার',
                ),
                style: TextStyle(
                  color: pillFg,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: ArabicText(
            item.arabic,
            key: ValueKey('detail-arabic-${item.id}'),
            size: store.arabicSize,
          ),
        ),
        if (store.showPron) ...[
          const SizedBox(height: 18),
          _label(context, tr('Pronunciation', 'উচ্চারণ')),
          Text(
            item.pron,
            key: ValueKey('detail-pron-${item.id}'),
            style: const TextStyle(
              fontSize: 17,
              height: 1.55,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (store.showMeaning) ...[
          const SizedBox(height: 16),
          _label(context, tr('Meaning', 'অর্থ')),
          Text(
            item.meaning,
            key: ValueKey('detail-meaning-${item.id}'),
            style: const TextStyle(fontSize: 15.5, height: 1.55),
          ),
        ],
        if (when != null) ...[
          const SizedBox(height: 16),
          Container(
            key: ValueKey('detail-when-${item.id}'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.today(b).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.today(b).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 20,
                  color: AppColors.today(b),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('When', 'কখন পড়বেন'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.today(b),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(when, style: const TextStyle(height: 1.45)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (item.ref != null) ...[
          const SizedBox(height: 12),
          if (item.sourceUrl case final url?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InkWell(
                key: ValueKey('detail-ref-link-${item.id}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final ok = await openExternal(Uri.parse(url));
                  if (!ok) {
                    showToast(
                      tr("Couldn't open the link", 'লিংকটি খোলা গেল না'),
                      error: true,
                    );
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: tr('Source: ${item.ref}', 'সূত্র: ${item.ref}'),
                        ),
                        const WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(start: 4),
                            child: Icon(Icons.open_in_new_rounded, size: 14),
                          ),
                        ),
                      ],
                    ),
                    key: ValueKey('detail-ref-${item.id}'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.today(b),
                      decoration: TextDecoration.underline,
                      decorationColor: AppColors.today(b),
                    ),
                  ),
                ),
              ),
            )
          else
            Text(
              tr('Source: ${item.ref}', 'সূত্র: ${item.ref}'),
              key: ValueKey('detail-ref-${item.id}'),
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
        ],
        if (item.gradeNoteText case final g?) ...[
          const SizedBox(height: 4),
          Text(
            g,
            key: ValueKey('detail-grade-${item.id}'),
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
            ),
          ),
        ],
        if (item.links.isNotEmpty)
          IbadatContentBuilder(
            builder: (context, c) {
              final chips = <Widget>[
                for (final id in item.links)
                  if (c.item(id) case final other?)
                    ActionChip(
                      key: ValueKey('detail-link-${item.id}-$id'),
                      label: Text(other.title),
                      onPressed: () => openIbadatItemById(context, c, id),
                    )
                  else if (c.dhikrById(id) case final d?)
                    ActionChip(
                      key: ValueKey('detail-link-${item.id}-$id'),
                      avatar: const IslamicIcon(IslamicGlyph.tasbih, size: 18),
                      label: Text(
                        '${tr('Tasbih', 'তাসবিহ')} · ${d.pron}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => openTasbih(context, mode: 'dhikr:$id'),
                    ),
              ];
              if (chips.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(context, tr('See also', 'আরও দেখুন')),
                    Wrap(spacing: 8, runSpacing: 6, children: chips),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: ValueKey('detail-copy-${item.id}'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: item.shareText()));
                showToast(tr('Copied', 'কপি হয়েছে'));
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(tr('Copy', 'কপি')),
            ),
            OutlinedButton.icon(
              key: ValueKey('detail-share-${item.id}'),
              onPressed: () async {
                final ok = await shareText(item.shareText());
                if (!ok) {
                  showToast(
                    tr("Couldn't open sharing", 'শেয়ার করা গেল না'),
                    error: true,
                  );
                }
              },
              icon: const Icon(Icons.share_rounded, size: 18),
              label: Text(tr('Share', 'শেয়ার')),
            ),
          ],
        ),
        const IbadatReviewNote(padding: EdgeInsets.only(top: 22)),
      ],
    );
  }
}

/// Arabic size, and whether the pronunciation and the meaning show. Remembered on the phone.
Future<void> showReadingSettings(
  BuildContext context,
  IbadatStore store,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Reading settings', 'পড়ার সেটিংস'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Arabic text size: ${store.arabicSize.round()}',
                'আরবি লেখার আকার: ${n(store.arabicSize.round())}',
              ),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Slider(
              key: const ValueKey('arabic-size-slider'),
              min: IbadatStore.kMinArabic,
              max: IbadatStore.kMaxArabic,
              divisions: (IbadatStore.kMaxArabic - IbadatStore.kMinArabic) ~/ 2,
              value: store.arabicSize,
              onChanged: store.setArabicSize,
            ),
            ArabicText(
              'بِسْمِ اللّٰهِ',
              size: store.arabicSize,
              align: TextAlign.center,
            ),
            const SizedBox(height: 4),
            SwitchListTile(
              key: const ValueKey('toggle-pron'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Show pronunciation', 'উচ্চারণ দেখান')),
              value: store.showPron,
              onChanged: store.setShowPron,
            ),
            SwitchListTile(
              key: const ValueKey('toggle-meaning'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Show meaning', 'অর্থ দেখান')),
              value: store.showMeaning,
              onChanged: store.setShowMeaning,
            ),
          ],
        ),
      ),
    ),
  ),
);

/// A search result that is one of the 99 names; opens it in a sheet.
class _NameHit extends StatelessWidget {
  const _NameHit({required this.name});
  final Name99 name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey('ibadat-name-hit-${name.n}'),
          leading: CircleAvatar(
            backgroundColor: AppColors.warn(b).withValues(alpha: 0.14),
            child: Text(
              n(name.n),
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: AppColors.warn(b),
              ),
            ),
          ),
          title: Text(
            name.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(
            '${tr('99 Names of Allah', 'আল্লাহর ৯৯ নাম')} · ${name.meaning}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: ArabicText(name.arabic, size: 20, maxLines: 1),
          ),
          onTap: () => showNameSheet(context, name),
        ),
      ),
    );
  }
}

/// A search result that is a section of "নামাজের নিয়ম"; opens the rules screen at that section.
class _RuleHit extends StatelessWidget {
  const _RuleHit({required this.rule});
  final RuleSection rule;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: ValueKey('ibadat-rule-hit-${rule.id}'),
          leading: IslamicIcon(IslamicGlyph.rules, color: AppColors.today(b)),
          title: Text(
            rule.title,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(tr('How to pray', 'নামাজের নিয়ম')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openIbadatRules(context, section: rule.id),
        ),
      ),
    );
  }
}
