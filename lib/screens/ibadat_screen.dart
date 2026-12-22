// The "ইবাদত" tab: the next prayer (→ prayer times), the dua of the day, and tiles for kalimas, the duas and
// surahs of salah, daily duas, morning & evening adhkar, the 99 names, how to pray, the tasbih counter, the Qibla
// and favourites.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../main.dart' show appState;
import '../models/ibadat.dart';
import '../services/ibadat_store.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../utils/prayer_alarms.dart' show waqtName;
import '../utils/prayer_anchor.dart' show prayerTimeLabel;
import '../utils/ramadan.dart' show countdownLabel;
import '../widgets/islamic_icons.dart';
import 'ibadat_names_screen.dart';
import 'ibadat_reading.dart';
import 'ibadat_rules_screen.dart';
import 'prayer_times_screen.dart';
import 'qibla_screen.dart' show openQibla;
import 'ramadan_screen.dart' show RamadanCard, openRamadan;
import 'tasbih_screen.dart';

void openIbadat(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const IbadatScreen()));

/// The Ibadat hub. As a tab ([inTab]) the home screen supplies the app bar.
class IbadatScreen extends StatefulWidget {
  const IbadatScreen({super.key, this.inTab = false, this.store});
  final bool inTab;
  final IbadatStore? store;

  @override
  State<IbadatScreen> createState() => _IbadatScreenState();
}

class _IbadatScreenState extends State<IbadatScreen> {
  late final IbadatStore _store = widget.store ?? IbadatStore.instance;

  @override
  void initState() {
    super.initState();
    _store.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: Listenable.merge([appState, _store]),
      builder: (context, _) => ListView(
        key: const ValueKey('ibadat-hub'),
        primary: false,
        padding: EdgeInsets.only(bottom: widget.inTab ? 120 : 32),
        children: [
          if (appState.showRamadan)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: RamadanCard(),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: NextPrayerCard(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _SearchBox(onTap: () => openIbadatSearch(context)),
          ),
          IbadatContentBuilder(
            builder: (context, c) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (c.duaOfTheDay(AppState.clock()) case final d?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: _DuaOfTheDay(
                      item: d,
                      onTap: () => openIbadatDetail(
                        context,
                        c.duaPool,
                        c.duaPool.indexOf(d),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: _tiles(context, c),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _ramadanRow(context),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
                  child: Text(
                    c.note,
                    key: const ValueKey('ibadat-note'),
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const IbadatReviewNote(
                  padding: EdgeInsets.fromLTRB(22, 10, 22, 0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (widget.inTab) return body;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Ibadat', 'ইবাদত'))),
      body: body,
    );
  }

  Widget _tiles(BuildContext context, IbadatContent c) {
    final b = Theme.of(context).brightness;
    String count(int k, String en, String bn) => tr('$k $en', '${n(k)}টি $bn');
    final favs = _store.favourites.where((id) => c.item(id) != null).length;
    final tiles = <Widget>[
      _Tile(
        id: 'kalima',
        icon: IbadatCategory.kalima.icon,
        title: IbadatCategory.kalima.title,
        subtitle: count(
          c.itemsOf(IbadatCategory.kalima).length,
          'kalimas',
          'কালেমা',
        ),
        color: AppColors.today(b),
        onTap: () => openIbadatList(context, IbadatCategory.kalima),
      ),
      _Tile(
        id: 'salah-duas',
        icon: IbadatCategory.salahDua.icon,
        title: IbadatCategory.salahDua.title,
        subtitle: count(
          c.itemsOf(IbadatCategory.salahDua).length,
          'duas',
          'দোয়া',
        ),
        color: AppColors.tomorrow(b),
        onTap: () => openIbadatList(context, IbadatCategory.salahDua),
      ),
      _Tile(
        id: 'surahs',
        icon: IbadatCategory.surah.icon,
        title: IbadatCategory.surah.title,
        subtitle: count(
          c.itemsOf(IbadatCategory.surah).length,
          'surahs',
          'সূরা',
        ),
        color: AppColors.warn(b),
        onTap: () => openIbadatList(context, IbadatCategory.surah),
      ),
      _Tile(
        id: 'daily-duas',
        icon: IbadatCategory.daily.icon,
        title: IbadatCategory.daily.title,
        subtitle: count(
          c.itemsOf(IbadatCategory.daily).length,
          'duas',
          'দোয়া',
        ),
        color: AppColors.today(b),
        onTap: () => openIbadatList(context, IbadatCategory.daily),
      ),
      _Tile(
        id: 'morning-evening',
        icon: IbadatCategory.morning.icon,
        title: IbadatCategory.morning.title,
        subtitle: count(
          c.itemsOf(IbadatCategory.morning).length,
          'adhkar',
          'আমল',
        ),
        color: AppColors.tomorrow(b),
        onTap: () => openIbadatList(context, IbadatCategory.morning),
      ),
      _Tile(
        id: 'names99',
        icon: IslamicGlyph.names99,
        title: tr('99 Names of Allah', 'আল্লাহর ৯৯ নাম'),
        subtitle: tr('Asmā’ul Ḥusnā', 'আসমাউল হুসনা'),
        color: AppColors.warn(b),
        onTap: () => openIbadatNames(context),
      ),
      _Tile(
        id: 'rules',
        icon: IslamicGlyph.rules,
        title: tr('How to pray', 'নামাজের নিয়ম'),
        subtitle: tr('Rak’ahs, wudu, steps', 'রাকাত, অজু, ধাপে ধাপে'),
        color: AppColors.tomorrow(b),
        onTap: () => openIbadatRules(context),
      ),
      _Tile(
        id: 'tasbih',
        icon: IslamicGlyph.tasbih,
        title: tr('Tasbih counter', 'তাসবিহ কাউন্টার'),
        subtitle: _store.todayTotal > 0
            ? tr('Today ${_store.todayTotal}', 'আজ ${n(_store.todayTotal)} বার')
            : tr('33 · 33 · 34, or your own', '৩৩ · ৩৩ · ৩৪ বা নিজের মতো'),
        color: AppColors.warn(b),
        onTap: () => openTasbih(context),
      ),
      _Tile(
        id: 'qibla',
        icon: IslamicGlyph.qibla,
        title: tr('Qibla', 'কিবলা'),
        subtitle: tr('Compass', 'কম্পাস'),
        color: AppColors.today(b),
        onTap: () => openQibla(context),
      ),
      _Tile(
        id: 'favourites',
        icon: IslamicGlyph.favourites,
        title: tr('Favourites', 'প্রিয়'),
        subtitle: favs == 0
            ? tr('None yet', 'এখনও নেই')
            : tr('$favs saved', '${n(favs)}টি রাখা'),
        color: AppColors.danger(b),
        onTap: () => openIbadatFavourites(context),
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: 10),
                  Expanded(
                    child: i + 1 < tiles.length
                        ? tiles[i + 1]
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _ramadanRow(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('ibadat-ramadan'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => openRamadan(context),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.dark_mode_rounded, color: AppColors.warn(b)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Ramadan', 'রমজান'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      tr(
                        'Sehri & Iftar, timetable, alarms',
                        'সেহরি-ইফতার, সময়সূচি, অ্যালার্ম',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// The next prayer, its time, how long until it starts, and the district. Tap → the prayer times page.
class NextPrayerCard extends StatefulWidget {
  const NextPrayerCard({super.key});

  @override
  State<NextPrayerCard> createState() => _NextPrayerCardState();
}

class _NextPrayerCardState extends State<NextPrayerCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // the countdown shows minutes; a few seconds' lag is fine
    _tick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = AppState.clock();
    final d = appState.ramadanDistrict;
    final st = WaqtState.of(now, d, appState.prayerCustom);
    final day = st.nextIsTomorrow
        ? DateTime(now.year, now.month, now.day + 1)
        : DateTime(now.year, now.month, now.day);
    final name = waqtName(st.next, day);
    final left = countdownLabel(st.nextAt.difference(now));
    const white = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.8);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          gradient: AppColors.heroGradient,
          borderRadius: BorderRadius.circular(20),
        ),
        child: InkWell(
          key: const ValueKey('ibadat-prayer-card'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => openPrayerTimes(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.mosque_rounded, color: white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        st.nextIsTomorrow
                            ? tr('Next · tomorrow', 'পরের ওয়াক্ত · আগামীকাল')
                            : tr('Next prayer', 'পরের ওয়াক্ত'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: soft,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      // wraps instead of cutting the time off (narrow screen / large font)
                      Text(
                        '$name · ${prayerTimeLabel(st.next, st.nextAt)}',
                        key: const ValueKey('ibadat-next-prayer'),
                        maxLines: 3,
                        softWrap: true,
                        style: const TextStyle(
                          color: white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        tr('in $left', 'শুরু হতে $left'),
                        key: const ValueKey('ibadat-next-countdown'),
                        maxLines: 3,
                        softWrap: true,
                        style: const TextStyle(
                          color: AppColors.aqua,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // district and the way in to every time: under the text, so the time has the full width
                      Row(
                        children: [
                          const Icon(
                            Icons.place_rounded,
                            size: 14,
                            color: white,
                          ),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              isBn ? d.bn : d.en,
                              key: const ValueKey('ibadat-district'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Text(
                            ' · ${tr('All times', 'সব সময়')}',
                            maxLines: 1,
                            style: TextStyle(color: soft, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: white),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchBox extends StatelessWidget {
  const _SearchBox({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: StadiumBorder(
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: InkWell(
        key: const ValueKey('ibadat-search'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr(
                    'Search duas, surahs, kalimas, names…',
                    'দোয়া, সূরা, কালেমা, নাম খুঁজুন…',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DuaOfTheDay extends StatelessWidget {
  const _DuaOfTheDay({required this.item, required this.onTap});
  final IbadatItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = Theme.of(context).brightness;
    final accent = AppColors.tomorrow(b);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const ValueKey('ibadat-dua-of-day'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IslamicIcon(IslamicGlyph.daily, size: 18, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      tr('Dua of the day', 'দিনের দোয়া'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                item.title,
                key: const ValueKey('ibadat-dua-of-day-title'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              // full width + right-aligned, so a one-line dua sits on the right like a longer one
              SizedBox(
                width: double.infinity,
                child: ArabicText(
                  item.arabic,
                  key: const ValueKey('ibadat-dua-of-day-arabic'),
                  size: 22,
                  maxLines: 2,
                  align: TextAlign.right,
                ),
              ),
              Text(
                item.pronPreview,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
  final String id, title, subtitle;
  final IslamicGlyph icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('ibadat-tile-$id'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 112),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: IslamicIcon(
                  icon,
                  key: ValueKey('ibadat-glyph-${icon.name}'),
                  color: color,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
