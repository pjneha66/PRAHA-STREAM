import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/books_extra_service.dart';
import '../services/debrid_service.dart';
import '../services/playback_tuning.dart';
import '../services/player_extras.dart';
import '../services/tmdb_client.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import 'extensions_screen.dart';
import 'jellyfin_screen.dart';
import 'network_tools_screen.dart';
import 'plugin_browser_screen.dart';
import 'profiles_screen.dart';
import 'source_settings_screen.dart';
import 'sync_backup_screen.dart';

/// Settings: TMDB key, accent palette, motion, extensions, live TV playlists
/// and the about block.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, this.onOpenLiveTv});

  final VoidCallback? onOpenLiveTv;

  String _maskKey(String key) {
    if (key.length <= 8) return '••••••';
    return '${key.substring(0, 4)}••••${key.substring(key.length - 4)}';
  }

  Future<void> _editImdx(BuildContext context, AppState app) async {
    final base = TextEditingController(text: app.settings.imdxBaseUrl);
    final key = TextEditingController(text: app.settings.imdxApiKey);
    var enabled = app.settings.imdxEnabled;
    String status = '';
    var verifying = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.praha;
        return StatefulBuilder(builder: (dialogContext, setDialogState) {
          return Dialog(
            backgroundColor: colors.surfaceHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: colors.lineStrong),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('IMDx metadata', style: dialogContext.texts.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'An optional, key-free IMDb-style metadata API (api.tiffara.com). TMDB stays the primary catalog; IMDx adds search results and richer details.',
                    style: dialogContext.texts.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: Text('Enable IMDx', style: dialogContext.texts.titleSmall?.copyWith(fontSize: 13))),
                      Switch(
                        value: enabled,
                        onChanged: (value) => setDialogState(() => enabled = value),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: base,
                    style: dialogContext.texts.bodyLarge?.copyWith(fontSize: 13),
                    decoration: const InputDecoration(labelText: 'Base URL (default https://api.tiffara.com)', isDense: true),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: key,
                    obscureText: true,
                    style: dialogContext.texts.bodyLarge?.copyWith(fontSize: 13),
                    decoration: const InputDecoration(labelText: 'API key (optional)', isDense: true),
                  ),
                  if (status.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(status, style: dialogContext.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Pressable(
                        onTap: verifying
                            ? null
                            : () async {
                                setDialogState(() {
                                  verifying = true;
                                  status = 'Checking…';
                                });
                                try {
                                  await BooksExtraService.imdxVerify(ImdxSettings(baseUrl: base.text, apiKey: key.text));
                                  setDialogState(() {
                                    verifying = false;
                                    status = 'IMDx answered.';
                                  });
                                } catch (error) {
                                  setDialogState(() {
                                    verifying = false;
                                    status = '$error';
                                  });
                                }
                              },
                        child: Text('Verify', style: dialogContext.texts.labelLarge?.copyWith(color: colors.accent)),
                      ),
                      const Spacer(),
                      Pressable(
                        onTap: () => Navigator.of(dialogContext).pop(),
                        child: Text('Cancel', style: dialogContext.texts.labelLarge?.copyWith(color: colors.muted)),
                      ),
                      const SizedBox(width: 16),
                      GradientButton(
                        label: 'Save',
                        height: 40,
                        onTap: () {
                          app.setImdx(enabled: enabled, baseUrl: base.text, apiKey: key.text);
                          Navigator.of(dialogContext).pop();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  Future<void> _editTmdbKey(BuildContext context, AppState app) async {
    final controller = TextEditingController(text: app.settings.tmdbKey);
    final result = await showDialog<({String key, bool disconnect})>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: colors.lineStrong),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TMDB API key', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text(
                  app.usingBuiltInTmdb
                      ? 'A built-in key is already working. Paste your own free key from themoviedb.org to use it instead — it stays on this device.'
                      : 'A free v3 key or v4 read token from themoviedb.org. It stays on this device.',
                  style: context.texts.bodySmall,
                ),
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(
                    color: colors.bgSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.lineStrong),
                  ),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    obscureText: true,
                    style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      hintText: 'Paste key…',
                      hintStyle: context.texts.bodyMedium?.copyWith(
                        color: colors.mutedDim,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (app.settings.tmdbKey.isNotEmpty)
                      Pressable(
                        onTap: () =>
                            Navigator.of(context)
                                .pop((key: '', disconnect: true)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          child: Text(
                            'Use built-in key',
                            style: context.texts.labelMedium?.copyWith(
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    Pressable(
                      onTap: () => Navigator.of(context).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Text(
                          'Cancel',
                          style: context.texts.labelLarge?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Save key',
                      height: 44,
                      onTap: () => Navigator.of(
                        context,
                      ).pop((key: controller.text.trim(), disconnect: false)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (result == null) return;
    if (result.disconnect) {
      await app.saveTmdbKey('');
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Using the built-in TMDB key')),
        );
      }
      return;
    }
    if (result.key.isEmpty) return;
    try {
      await app.saveTmdbKey(result.key);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your TMDB key is active')),
        );
      }
    } on TmdbException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not verify that key.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            PrahaSpace.pageH,
            topInset > 0 ? 8 : 14,
            PrahaSpace.pageH,
            40,
          ),
          children: [
            Row(
              children: [
                GlassIconButton(
                  icon: Icons.arrow_back_rounded,
                  onTap: () => Navigator.of(context).maybePop(),
                  tooltip: 'Back',
                ),
                const SizedBox(width: 12),
                Text(
                  'Settings',
                  style: context.texts.headlineMedium?.copyWith(fontSize: 24),
                ),
              ],
            ),
            const SizedBox(height: 16),
            GlassCard(
              glow: true,
              padding: const EdgeInsets.all(18),
              radius: 26,
              child: Row(
                children: [
                  const PrahaMark(size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PRAHA STREAM',
                          style: context.texts.titleLarge?.copyWith(
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Version $kAppVersion · Aurora UI',
                          style: context.texts.bodySmall?.copyWith(
                            color: colors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Your world. Just press play.',
                          style: context.texts.labelSmall?.copyWith(
                            color: colors.accent,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Metadata', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              onTap: () => _editTmdbKey(context, app),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    _RowIcon(icon: Icons.key_rounded, active: app.hasTmdb),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'TMDB API key',
                            style: context.texts.titleSmall?.copyWith(
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            app.settings.tmdbKey.isNotEmpty
                                ? 'Your key · ${_maskKey(app.settings.tmdbKey)}'
                                : (app.hasTmdb
                                      ? 'Built-in key active · works out of the box'
                                      : 'Not connected — tap to add your free key'),
                            style: context.texts.bodySmall?.copyWith(
                              color: app.hasTmdb
                                  ? colors.success
                                  : colors.mutedDim,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              onTap: () => _editImdx(context, app),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    _RowIcon(icon: Icons.manage_search_rounded, active: app.settings.imdxEnabled),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('IMDx metadata', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                          const SizedBox(height: 2),
                          Text(
                            app.settings.imdxEnabled
                                ? 'On · ${app.settings.imdxBaseUrl.isEmpty ? 'api.tiffara.com' : app.settings.imdxBaseUrl}'
                                : 'Off · extra IMDb-style metadata for Discover',
                            style: context.texts.bodySmall?.copyWith(
                              color: app.settings.imdxEnabled ? colors.success : colors.mutedDim,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Profiles', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Column(
                children: [
                  _LinkRow(
                    icon: Icons.people_alt_rounded,
                    title: 'Profiles & PIN',
                    subtitle:
                        '${app.profile.emoji} ${app.profile.name} · ${app.profiles.length} profile${app.profiles.length == 1 ? '' : 's'}${app.hasPin ? ' · PIN on' : ''}',
                    onTap: () => Navigator.of(context).push(prahaRoute(const ProfilesScreen())),
                  ),
                  if (app.hasPin) ...[
                    Divider(color: colors.line, height: 1, indent: 62),
                    _LinkRow(
                      icon: Icons.lock_rounded,
                      title: 'Lock now',
                      subtitle: 'Require the PIN to come back',
                      onTap: app.lock,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Appearance', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Accent palette',
                    style: context.texts.titleSmall?.copyWith(fontSize: 13.5),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: [
                      for (final palette in PrahaPalette.all)
                        _PaletteSwatch(
                          palette: palette,
                          selected: app.settings.accentId == palette.id,
                          onTap: () => app.setAccent(palette.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Divider(color: colors.line, height: 1),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _RowIcon(
                        icon: Icons.waves_rounded,
                        active: app.settings.reduceMotion,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Reduce motion',
                              style: context.texts.titleSmall?.copyWith(
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Calmer transitions and a still aurora.',
                              style: context.texts.bodySmall?.copyWith(
                                color: colors.mutedDim,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: app.settings.reduceMotion,
                        onChanged: app.setReduceMotion,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(color: colors.line, height: 1),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      _RowIcon(
                        icon: Icons.movie_filter_rounded,
                        active: app.settings.preferMpv,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Prefer mpv engine',
                              style: context.texts.titleSmall?.copyWith(
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Play network streams with libmpv instead of Media3.',
                              style: context.texts.bodySmall?.copyWith(
                                color: colors.mutedDim,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: app.settings.preferMpv,
                        onChanged: app.setPreferMpv,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Playback tuning', caps: true),
            const _PlaybackTuningCard(),
            const SizedBox(height: 24),
            const SectionHeader(title: 'Sources', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Column(
                children: [
                  _LinkRow(
                    icon: Icons.tune_rounded,
                    title: 'Scrapers & debrid',
                    subtitle: app.settings.useFilmScrapers
                        ? 'Film scrapers on · ${debridLabel(app.settings.debridProvider)}'
                        : 'Film scrapers off · ${debridLabel(app.settings.debridProvider)}',
                    onTap: () => Navigator.of(context).push(prahaRoute(const SourceSettingsScreen())),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.extension_rounded,
                    title: 'Extensions',
                    subtitle: app.addons.isEmpty
                        ? 'No addons installed'
                        : '${app.addons.length} addon${app.addons.length == 1 ? '' : 's'} · Stremio protocol',
                    onTap: () =>
                        Navigator.of(context)
                            .push(prahaRoute(const ExtensionsScreen())),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.extension_rounded,
                    title: 'Plugin repositories',
                    subtitle: 'JS plugins, scraper lists & Vega providers',
                    onTap: () => Navigator.of(context).push(prahaRoute(const PluginBrowserScreen())),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.live_tv_rounded,
                    title: 'Live TV playlists',
                    subtitle: app.playlists.isEmpty
                        ? 'No M3U playlist added'
                        : '${app.playlists.length} playlist${app.playlists.length == 1 ? '' : 's'}',
                    onTap: onOpenLiveTv,
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.dns_rounded,
                    title: 'Jellyfin server',
                    subtitle: 'Sign in and play your own library',
                    onTap: () => Navigator.of(context).push(prahaRoute(const JellyfinScreen())),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.vpn_lock_rounded,
                    title: 'Network, DNS & VPN',
                    subtitle: 'Encrypted DNS, DNS-only VPN, stream proxy',
                    onTap: () => Navigator.of(context).push(prahaRoute(const NetworkToolsScreen())),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.sync_rounded,
                    title: 'Sync & backup',
                    subtitle: 'MDBList, Trakt, Simkl, backups, updates',
                    onTap: () => Navigator.of(context).push(prahaRoute(const SyncBackupScreen())),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'About', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Column(
                children: [
                  const _LinkRow(
                    icon: Icons.info_outline_rounded,
                    title: 'Version',
                    subtitle: kAppVersion,
                    onTap: null,
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  _LinkRow(
                    icon: Icons.code_rounded,
                    title: 'Source on GitHub',
                    subtitle: 'pjneha66/PRAHA-STREAM',
                    onTap: () => launchUrl(
                      Uri.parse('https://github.com/pjneha66/PRAHA-STREAM'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  Divider(color: colors.line, height: 1, indent: 62),
                  const _LinkRow(
                    icon: Icons.gavel_rounded,
                    title: 'Licence',
                    subtitle: 'GPL-3.0-only',
                    onTap: null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.icon, required this.active});

  final IconData icon;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: active
            ? colors.accent.withValues(alpha: 0.16)
            : colors.surfaceHigher,
        border: Border.all(
          color: active ? colors.accent.withValues(alpha: 0.35) : colors.line,
        ),
      ),
      child: Icon(icon, size: 19, color: active ? colors.accent : colors.muted),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          _RowIcon(icon: icon, active: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.texts.titleSmall?.copyWith(fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.bodySmall?.copyWith(
                    color: colors.mutedDim,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: colors.mutedDim),
        ],
      ),
    );
    if (onTap == null) return content;
    return Pressable(onTap: onTap, scale: 0.99, child: content);
  }
}

class _PaletteSwatch extends StatelessWidget {
  const _PaletteSwatch({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final PrahaPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 46,
            height: 46,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? palette.accent : colors.lineStrong,
                width: selected ? 2.5 : 1,
              ),
            ),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: palette.gradient,
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: palette.accent.withValues(alpha: 0.45),
                          blurRadius: 16,
                        ),
                      ]
                    : null,
              ),
              child: selected
                  ? Icon(Icons.check_rounded, color: palette.ink, size: 20)
                  : null,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            palette.name,
            style: context.texts.labelSmall?.copyWith(
              color: selected ? colors.text : colors.mutedDim,
              fontSize: 10,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}


/// Night-mode compression, the peak limiter and the demuxer buffer size
/// (port of the Media3 plugin's tuning decisions; applied to the mpv engine).
class _PlaybackTuningCard extends StatefulWidget {
  const _PlaybackTuningCard();

  @override
  State<_PlaybackTuningCard> createState() => _PlaybackTuningCardState();
}

class _PlaybackTuningCardState extends State<_PlaybackTuningCard> {
  bool _night = false;
  bool _limiter = false;
  int _buffer = 128;
  List<String> _shaders = const [];
  bool _refreshMatch = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Future.wait([PlaybackTuning.load(), PlaybackTuning.loadExtras()]).then((values) {
      if (!mounted) return;
      final value = values[0] as ({bool nightMode, bool peakLimiter, int bufferMb});
      final extras = values[1] as ({List<String> shaders, bool refreshMatch});
      setState(() {
        _night = value.nightMode;
        _limiter = value.peakLimiter;
        _buffer = value.bufferMb;
        _shaders = extras.shaders;
        _refreshMatch = extras.refreshMatch;
        _loaded = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    if (!_loaded) {
      return const GlassCard(padding: EdgeInsets.all(16), radius: 22, child: SizedBox(height: 64, child: Center(child: CircularProgressIndicator(strokeWidth: 2))));
    }
    return GlassCard(
      padding: const EdgeInsets.all(16),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Night mode', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    Text('Compress loud dialogue for quiet listening (mpv engine).', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                  ],
                ),
              ),
              Switch(
                value: _night,
                onChanged: (value) {
                  setState(() => _night = value);
                  PlaybackTuning.save(nightMode: value);
                },
              ),
            ],
          ),
          Divider(color: colors.line, height: 22),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Peak limiter', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    Text('Prevent clipping at high volume (mpv engine).', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                  ],
                ),
              ),
              Switch(
                value: _limiter,
                onChanged: (value) {
                  setState(() => _limiter = value);
                  PlaybackTuning.save(peakLimiter: value);
                },
              ),
            ],
          ),
          Divider(color: colors.line, height: 22),
          Text('Buffer size', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final size in const [64, 128, 256])
                AuroraChip(
                  label: '$size MB',
                  selected: _buffer == size,
                  onTap: () {
                    setState(() => _buffer = size);
                    PlaybackTuning.save(bufferMb: size);
                  },
                ),
            ],
          ),
          Divider(color: colors.line, height: 22),
          Text('Upscaling shaders', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final shader in playerShaders)
                AuroraChip(
                  label: shader.name,
                  selected: _shaders.contains(shader.id),
                  onTap: () {
                    final next = Set<String>.from(_shaders);
                    if (!next.add(shader.id)) next.remove(shader.id);
                    setState(() => _shaders = next.toList());
                    PlaybackTuning.saveExtras(shaders: _shaders);
                  },
                ),
            ],
          ),
          Divider(color: colors.line, height: 22),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Match refresh rate', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    Text('Pick the smallest panel rate that shows the video frame rate evenly (mpv engine).', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                  ],
                ),
              ),
              Switch(
                value: _refreshMatch,
                onChanged: (value) {
                  setState(() => _refreshMatch = value);
                  PlaybackTuning.saveExtras(refreshMatch: value);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
