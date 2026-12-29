import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import 'anime_screen.dart';
import 'archive_reading_screen.dart';
import 'book_sites_screen.dart';
import 'eco_explorer_screen.dart';
import 'eco_manga_screen.dart';
import 'ecosystems_screen.dart';
import 'audiobooks_screen.dart';
import 'books_screen.dart';
import 'comics_screen.dart';
import 'downloads_screen.dart';
import 'cloudstream_screen.dart';
import 'collections_screen.dart';
import 'dub_studio_screen.dart';
import 'epub_library_screen.dart';
import 'extra_reading_screen.dart';
import 'jellyfin_screen.dart';
import 'calendar_screen.dart';
import 'extensions_screen.dart';
import 'hikari_screen.dart';
import 'manga_screen.dart';
import 'music_screen.dart';
import 'novels_screen.dart';
import 'nuvio_screen.dart';
import 'profiles_screen.dart';
import 'reading_list_screen.dart';
import 'radio_screen.dart';
import 'rule_scraper_screen.dart';
import 'settings_screen.dart';
import 'telegram_screen.dart';
import 'shorts_screen.dart';
import 'youtube_flow_screen.dart';

class _MoreEntry {
  final String title;
  final String subtitle;
  final IconData icon;
  final WidgetBuilder builder;
  const _MoreEntry(this.title, this.subtitle, this.icon, this.builder);
}

/// The More hub: every section that is not one of the four main tabs lives
/// here, plus Settings. Features still to be ported to the Flutter preview are
/// listed at the bottom so nothing is hidden.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, required this.onOpenTab});

  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;

    final entries = <_MoreEntry>[
      _MoreEntry('Anime', 'AniList catalog · streams from addons', Icons.animation_rounded, (_) => const AnimeScreen()),
      _MoreEntry('Flow', 'YouTube & Music · InnerTube + mirrors', Icons.smart_display_rounded, (_) => const YoutubeFlowScreen()),
      _MoreEntry('Jellyfin', 'Your own media server library', Icons.dns_rounded, (_) => const JellyfinScreen()),
      _MoreEntry('Music', 'Audius free full tracks & queue player', Icons.music_note_rounded, (_) => const MusicScreen()),
      _MoreEntry('Audiobooks', 'LibriVox free audiobooks & chapter player', Icons.headphones_rounded, (_) => const AudiobooksScreen()),
      _MoreEntry('Radio', 'SomaFM & Radio Browser stations', Icons.radio_rounded, (_) => const RadioScreen()),
      _MoreEntry('Manga', 'MangaDex + 308 roster sites & readers', Icons.menu_book_rounded, (_) => const MangaScreen()),
      _MoreEntry('More manga', 'WeebCentral · WEBTOON · Kotatsu', Icons.auto_stories_rounded, (_) => const ExtraReadingScreen(kind: 'manga')),
      _MoreEntry('Comics', 'Comick multi-source search & reader', Icons.collections_bookmark_rounded, (_) => const ComicsScreen()),
      _MoreEntry('More comics', 'Sanka · WEBTOON · WeebCentral · MangaDex', Icons.local_library_rounded, (_) => const ExtraReadingScreen(kind: 'comic')),
      _MoreEntry('Novels', 'LNReader plugins in a JS sandbox', Icons.import_contacts_rounded, (_) => const NovelsScreen()),
      _MoreEntry('Reading list', 'Saved comics & manga', Icons.bookmarks_rounded, (_) => const ReadingListScreen()),
      _MoreEntry('Manga extensions', 'AnymeX manga & Sora manga modules', Icons.extension_rounded, (_) => const EcoMangaScreen()),
      _MoreEntry('Books', 'Project Gutenberg, Bookracy & reader', Icons.auto_stories_rounded, (_) => const BooksScreen()),
      _MoreEntry('Book sites', 'Anna’s Archive, WeLib, Z-Library & more', Icons.travel_explore_rounded, (_) => const BookSitesScreen()),
      _MoreEntry('Archive', 'Internet Archive & Open Library', Icons.account_balance_rounded, (_) => const ArchiveReadingScreen()),
      _MoreEntry('EPUB library', 'Your .epub books kept on device', Icons.book_rounded, (_) => const EpubLibraryScreen()),
      _MoreEntry('Shorts', 'Short films from your addons', Icons.movie_creation_rounded, (_) => const ShortsScreen()),
      _MoreEntry('Calendar', 'Anime, film & series releases', Icons.calendar_month_rounded, (_) => const CalendarScreen()),
      _MoreEntry('Collections', 'Franchises, universes & TMDB collections', Icons.layers_rounded, (_) => const CollectionsScreen()),
      _MoreEntry('Telegram', 'Public channel videos from t.me', Icons.telegram_rounded, (_) => const TelegramScreen()),
      _MoreEntry('Downloads', 'Offline files, multi-connection engine', Icons.download_rounded, (_) => const DownloadsScreen()),
      _MoreEntry('Dub Studio', 'Speak subtitle cues over a video', Icons.record_voice_over_rounded, (_) => const DubStudioScreen()),
      _MoreEntry('Nuvio', 'Scraper repositories for extra sources', Icons.travel_explore_rounded, (_) => const NuvioScreen()),
      _MoreEntry('Profiles', 'Switching, avatars and PIN locks', Icons.people_alt_rounded, (_) => const ProfilesScreen()),
      _MoreEntry('Extensions', 'Stremio addons: install & manage', Icons.extension_rounded, (_) => const ExtensionsScreen()),
      _MoreEntry('CloudStream', 'Native .cs3 extensions & providers', Icons.widgets_rounded, (_) => const CloudStreamScreen()),
      _MoreEntry('Hikari', '.hiki packages & their providers', Icons.apps_rounded, (_) => const HikariScreen()),
      _MoreEntry('Extension ecosystems', 'Sora · SkyStream · Zangetsu · AnymeX', Icons.hub_rounded, (_) => const EcosystemsScreen()),
      _MoreEntry('Ecosystem sources', 'Browse installed ecosystem catalogs', Icons.public_rounded, (_) => const EcoExplorerScreen()),
      _MoreEntry('Rule sources', 'JSON-rule scrapers (UniversalScraper rules)', Icons.data_object_rounded, (_) => const RuleScraperScreen()),
      _MoreEntry(
        'Settings',
        'TMDB key, palettes, sources & about',
        Icons.settings_rounded,
        (screenContext) => SettingsScreen(
          onOpenLiveTv: () {
            Navigator.of(screenContext).pop();
            onOpenTab(3);
          },
        ),
      ),
    ];

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset + 16, PrahaSpace.pageH, 130),
      children: [
        Text('More', style: context.texts.displayLarge?.copyWith(fontSize: 32)),
        const SizedBox(height: 4),
        Text('Everything in PRAHA STREAM, one place.', style: context.texts.bodyMedium),
        const SizedBox(height: 18),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.98,
          ),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return _MoreTile(entry: entry);
          },
        ),
        const SizedBox(height: 26),
        const SectionHeader(title: 'The full port list', caps: true),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
          child: GlassCard(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Everything the full 2.11.59 app has is now in this preview:',
                  style: context.texts.bodySmall?.copyWith(color: colors.muted),
                ),
                const SizedBox(height: 8),
                Text(
                  'Comics & extra manga sources · Novels (built-in readers, LNReader plugins, Sora novel modules) · all 308 manga sites · EPUB & Internet Archive · Book sites, Bookracy & IMDx · Downloads · Dub Studio · Profiles/PIN · Flow/YouTube · Jellyfin · Debrid, 40 film scrapers, subtitles & intro skip · CloudStream, Nuvio, Hikari, rule scrapers & Sora/SkyStream/Zangetsu/AnymeX ecosystems · TorrServer · Media3 & mpv playback · AniCore anime & Anikura discussions',
                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, height: 1.5, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({required this.entry});

  final _MoreEntry entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 22,
      onTap: () {
        final navigator = Navigator.of(context);
        navigator.push(prahaRoute(entry.builder(navigator.context)));
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: [colors.accent.withValues(alpha: 0.24), colors.accentAlt.withValues(alpha: 0.12)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: colors.accent.withValues(alpha: 0.32)),
            ),
            child: Icon(entry.icon, color: colors.accent, size: 22),
          ),
          const Spacer(),
          Text(entry.title, style: context.texts.titleMedium?.copyWith(fontSize: 15)),
          const SizedBox(height: 3),
          Text(
            entry.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.2, height: 1.3),
          ),
        ],
      ),
    );
  }
}
