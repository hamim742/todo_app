// "আল্লাহর ৯৯ নাম": the 99 names of Allah as a searchable grid of cards (number, Arabic, transliteration, meaning);
// a card opens the whole name in a bottom sheet. The note on top says where the list comes from and how it is graded.

import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../models/ibadat.dart';
import '../services/app_links.dart' show openExternal;
import '../theme.dart';
import '../widgets/islamic_icons.dart';
import 'ibadat_reading.dart';

void openIbadatNames(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const IbadatNamesScreen()));

class IbadatNamesScreen extends StatefulWidget {
  const IbadatNamesScreen({super.key});

  @override
  State<IbadatNamesScreen> createState() => _IbadatNamesScreenState();
}

class _IbadatNamesScreenState extends State<IbadatNamesScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    return Scaffold(
      appBar: AppBar(
        title: IslamicTitle(
          IslamicGlyph.names99,
          tr('99 Names of Allah', 'আল্লাহর ৯৯ নাম'),
          color: AppColors.today(b),
        ),
      ),
      body: IbadatContentBuilder(
        builder: (context, c) {
          final all = c.names99;
          final q = _q.text.trim();
          final list = q.isEmpty ? all.names : all.search(q);
          return LayoutBuilder(
            builder: (context, box) {
              final cols = box.maxWidth >= 600 ? 3 : 2;
              final rows = (list.length / cols).ceil();
              return ListView.builder(
                key: const ValueKey('names99-list'),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: 2 + (list.isEmpty ? 1 : rows),
                itemBuilder: (context, i) {
                  if (i == 0) return _Header(names: all);
                  if (i == 1) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 12),
                      child: TextField(
                        key: const ValueKey('names99-search'),
                        controller: _q,
                        onChanged: (_) => setState(() {}),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: tr(
                            'Search by number, name or meaning',
                            'নম্বর, নাম বা অর্থ দিয়ে খুঁজুন',
                          ),
                          suffixIcon: q.isEmpty
                              ? null
                              : IconButton(
                                  key: const ValueKey('names99-search-clear'),
                                  tooltip: tr('Clear', 'মুছুন'),
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () => setState(_q.clear),
                                ),
                        ),
                      ),
                    );
                  }
                  if (list.isEmpty) {
                    return Padding(
                      key: const ValueKey('names99-empty'),
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Text(
                        tr(
                          'No name matches “$q”',
                          '“$q” — কোনো নাম পাওয়া যায়নি',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  final r = i - 2;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var k = 0; k < cols; k++) ...[
                            if (k > 0) const SizedBox(width: 10),
                            Expanded(
                              child: r * cols + k < list.length
                                  ? NameCard(name: list[r * cols + k])
                                  : const SizedBox(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

/// Where the list comes from, how it is graded, and how this edition numbers it — small, above the grid.
class _Header extends StatelessWidget {
  const _Header({required this.names});
  final Names99 names;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final url = names.sourceUrl;
    return Container(
      key: const ValueKey('names99-note'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warn(b).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warn(b).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            names.gradingNote,
            key: const ValueKey('names99-grading-note'),
            style: const TextStyle(fontSize: 12.5, height: 1.45),
          ),
          const SizedBox(height: 6),
          Text(
            names.editionNoteText,
            key: const ValueKey('names99-edition-note'),
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (url != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('names99-source'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => openExternal(Uri.parse(url)),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(tr('Source', 'সূত্র')),
              ),
            ),
        ],
      ),
    );
  }
}

/// One name in the grid: its number, the Arabic, the transliteration and a short meaning. Tap → [showNameSheet].
class NameCard extends StatelessWidget {
  const NameCard({super.key, required this.name});
  final Name99 name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('name99-${name.n}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => showNameSheet(context, name),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _NumberBadge(number: name.n, color: AppColors.today(b)),
              ),
              ArabicText(
                name.arabic,
                size: 26,
                maxLines: 1,
                align: TextAlign.center,
              ),
              Text(
                name.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                name.meaning,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NumberBadge extends StatelessWidget {
  const _NumberBadge({required this.number, required this.color});
  final int number;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 26),
    height: 26,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Text(
      n(number),
      style: TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
        color: color,
      ),
    ),
  );
}

/// The whole name: number, large Arabic, the transliteration and the meaning in both languages.
Future<void> showNameSheet(BuildContext context, Name99 name) {
  final total = IbadatContent.loaded?.names99.names.length ?? 99;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      final b = Theme.of(context).brightness;
      return SafeArea(
        child: SingleChildScrollView(
          key: ValueKey('name99-sheet-${name.n}'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                child: Text(
                  tr(
                    'Name ${name.n} of $total',
                    '${n(total)}টির মধ্যে ${n(name.n)} নম্বর নাম',
                  ),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.today(b),
                  ),
                ),
              ),
              ArabicText(name.arabic, size: 42, align: TextAlign.center),
              Text(
                name.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                isBn ? name.en : name.bn,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              Text(
                tr('Meaning', 'অর্থ'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name.meaning,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 4),
              Text(
                isBn ? name.meaningEn : name.meaningBn,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
