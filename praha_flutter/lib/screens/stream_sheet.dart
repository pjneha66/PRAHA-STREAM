import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/addon.dart';
import '../models/media_item.dart';
import '../navigation.dart';
import '../services/addon_client.dart';
import '../services/app_state.dart';
import '../services/download_manager.dart';
import '../services/nuvio_service.dart';
import '../services/torr_server_service.dart';
import '../services/stream_rank.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'downloads_screen.dart';
import 'extensions_screen.dart';
import 'player_screen.dart';

/// The ranked source picker. It asks every enabled stream addon for the title
/// in parallel, merges the answers and sorts them best-first: resolution,
/// seeders, file size and debrid cache decide the order.
class StreamSheet extends StatefulWidget {
  const StreamSheet({super.key, required this.media, this.season, this.episode});

  final MediaItem media;
  final int? season;
  final int? episode;

  @override
  State<StreamSheet> createState() => _StreamSheetState();
}

class _StreamSheetState extends State<StreamSheet> {
  bool _loading = true;
  bool _noAddons = false;
  int _addonCount = 0;
  String? _error;
  List<StreamSource> _streams = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final app = context.read<AppState>();
    final addons = app.addons.where((addon) => addon.enabled && addon.supportsStreams).toList();
    final nuvioService = NuvioService();
    final nuvioRepos = (await nuvioService.repositories()).where((repo) => repo.enabled).toList();
    final hasNuvio = nuvioRepos.any((repo) => repo.scrapers.any((scraper) => scraper.enabled));
    setState(() {
      _loading = true;
      _error = null;
      _noAddons = addons.isEmpty && !hasNuvio;
      _addonCount = addons.length + (hasNuvio ? 1 : 0);
    });
    if (addons.isEmpty && !hasNuvio) {
      nuvioService.dispose();
      if (mounted) setState(() => _loading = false);
      return;
    }
    final client = AddonClient();
    try {
      final id = widget.media.stremioId +
          (widget.season != null && widget.episode != null ? ':${widget.season}:${widget.episode}' : '');
      final addonFuture = Future.wait(addons.map((addon) async {
        try {
          return await client.fetchStreams(addon, type: widget.media.stremioType, id: id);
        } catch (_) {
          return <StreamSource>[];
        }
      }));
      final nuvioFuture = hasNuvio
          ? nuvioService
              .findStreams(
                nuvioRepos,
                tmdbId: '${widget.media.id}',
                mediaType: widget.media.type == MediaType.movie ? 'movie' : 'series',
                season: widget.season,
                episode: widget.episode,
                tmdbKey: app.tmdbKey,
              )
              .then((result) => result.streams)
              .catchError((_) => <StreamSource>[])
          : Future.value(<StreamSource>[]);
      final lists = await addonFuture;
      final nuvioStreams = await nuvioFuture;
      final combined = <StreamSource>[];
      for (final list in lists) {
        combined.addAll(list);
      }
      combined.addAll(nuvioStreams);
      if (!mounted) return;
      setState(() {
        _streams = rankStreams(combined);
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'The addons could not be reached. Check your connection and retry.';
          _loading = false;
        });
      }
    } finally {
      client.dispose();
      nuvioService.dispose();
    }
  }

  String? get _episodeLabel =>
      widget.season != null && widget.episode != null ? 'S${widget.season} · E${widget.episode}' : null;

  void _download(StreamSource stream) {
    final url = stream.url;
    if (url == null) return;
    final manager = context.read<DownloadManager>();
    final title = [widget.media.title, ?_episodeLabel].join(' · ');
    final id = manager.enqueue(
      url,
      title: title,
      headers: stream.headers,
      subtitle: [_episodeLabel, stream.addonName].whereType<String>().join(' · '),
      posterUrl: widget.media.posterUrl,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(id == null ? 'That source is already in your downloads.' : 'Download started — find it under Downloads.')),
    );
  }

  void _openDownloads() {
    Navigator.of(context).push(prahaRoute(const DownloadsScreen()));
  }

  void _openExtensions() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(prahaRoute(const ExtensionsScreen()));
  }

  bool _isHttpPlayable(StreamSource stream) {
    final url = stream.url;
    return url != null && RegExp(r'^https?://').hasMatch(url);
  }

  bool _isTorrent(StreamSource stream) {
    if (_isHttpPlayable(stream)) return false;
    final url = stream.url ?? '';
    return url.startsWith('magnet:') || stream.infoHash != null;
  }

  PlaybackSource _sourceOf(StreamSource stream) => PlaybackSource(
        url: stream.url!,
        mediaTitle: widget.media.title,
        subtitle: [?_episodeLabel, stream.addonName].join(' · '),
        sourceName: stream.addonName,
        media: widget.media,
        episodeLabel: _episodeLabel,
        headers: stream.headers,
      );

  Future<void> _play(int streamIndex) async {
    final selected = _streams[streamIndex];
    final playable = <PlaybackSource>[];
    var initialIndex = 0;
    for (var i = 0; i < _streams.length; i++) {
      final stream = _streams[i];
      if (!_isHttpPlayable(stream)) continue;
      if (i == streamIndex) initialIndex = playable.length;
      playable.add(_sourceOf(stream));
    }
    final isTorrent = _isTorrent(selected);
    if (playable.isEmpty && !isTorrent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That source has no playable address.')),
      );
      return;
    }
    final navigator = Navigator.of(context);
    if (isTorrent) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(const SnackBar(content: Text('Starting TorrServer and fetching the torrent…')));
      try {
        final title = [
          widget.media.title,
          if (widget.season != null && widget.episode != null)
            'S${widget.season!.toString().padLeft(2, '0')}E${widget.episode!.toString().padLeft(2, '0')}',
        ].join(' ');
        final link = (selected.url?.startsWith('magnet:') ?? false)
            ? selected.url!
            : (selected.infoHash ?? selected.url ?? '');
        final resolved = await TorrServerService.resolveStream(
          link,
          title: title,
          season: widget.season,
          episode: widget.episode,
        );
        if (!mounted) return;
        navigator.pop();
        navigator.push(prahaRoute(PlayerScreen(
          queue: [
            PlaybackSource(
              url: resolved.streamUrl,
              mediaTitle: widget.media.title,
              subtitle: [?_episodeLabel, 'TorrServer'].join(' · '),
              sourceName: 'TorrServer',
              media: widget.media,
              episodeLabel: _episodeLabel,
            ),
            ...playable,
          ],
        )));
      } catch (error) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(SnackBar(
          content: Text(error is TorrServerException ? error.message : 'TorrServer could not start that torrent.'),
        ));
      }
      return;
    }
    navigator.pop();
    navigator.push(prahaRoute(PlayerScreen(queue: playable, initialIndex: initialIndex)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return DraggableScrollableSheet(
      initialChildSize: 0.74,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: colors.bgSoft,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
            border: Border.all(color: colors.lineStrong),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 40, offset: const Offset(0, -10)),
            ],
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.mutedDim.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Choose a source', style: context.texts.titleLarge),
                          const SizedBox(height: 2),
                          Text(
                            [
                              widget.media.title,
                              ?_episodeLabel,
                              if (_addonCount > 0) '$_addonCount addon${_addonCount == 1 ? '' : 's'}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.bodySmall?.copyWith(color: colors.muted),
                          ),
                        ],
                      ),
                    ),
                    GlassIconButton(icon: Icons.download_rounded, size: 38, iconSize: 18, tooltip: 'Downloads', onTap: _openDownloads),
                    const SizedBox(width: 6),
                    GlassIconButton(icon: Icons.refresh_rounded, size: 38, iconSize: 18, tooltip: 'Refresh', onTap: _loading ? null : _load),
                    const SizedBox(width: 6),
                    GlassIconButton(
                      icon: Icons.close_rounded,
                      size: 38,
                      iconSize: 18,
                      tooltip: 'Close',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Expanded(child: _buildBody(colors, scrollController)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody(PrahaColors colors, ScrollController scrollController) {
    if (_loading) {
      return ListView.separated(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
        itemCount: 5,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 82, radius: 20),
      );
    }
    if (_error != null) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 30),
        children: [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Couldn’t reach your addons',
            message: _error!,
            action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
          ),
        ],
      );
    }
    if (_noAddons) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
        children: [
          EmptyState(
            icon: Icons.extension_rounded,
            title: 'No stream addons yet',
            message: 'Add a Stremio stream addon — Torrentio, for example — and PRAHA will rank its sources for every title automatically.',
            action: GradientButton(label: 'Manage extensions', icon: Icons.add_rounded, onTap: _openExtensions),
          ),
        ],
      );
    }
    if (_streams.isEmpty) {
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
        children: [
          EmptyState(
            icon: Icons.search_off_rounded,
            title: 'No sources found',
            message: 'Your addons answered but listed nothing for this title. Another addon may have it.',
            action: GradientButton(label: 'Refresh', icon: Icons.refresh_rounded, onTap: _load),
          ),
        ],
      );
    }
    return ListView.separated(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 34),
      itemCount: _streams.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final stream = _streams[index];
        final insight = analyzeStream(stream.analysisText);
        return Reveal(
          index: index > 10 ? 10 : index,
          offsetY: 12,
          child: _StreamTile(
            stream: stream,
            insight: insight,
            onTap: () => _play(index),
            onDownload: stream.playable && stream.url != null ? () => _download(stream) : null,
          ),
        );
      },
    );
  }
}

class _StreamTile extends StatelessWidget {
  const _StreamTile({required this.stream, required this.insight, required this.onTap, this.onDownload});

  final StreamSource stream;
  final StreamInsight insight;
  final VoidCallback onTap;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final title = stream.displayTitle;
    final description = (stream.description ?? '').trim();
    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 20,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LetterBadge(text: stream.addonName, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8, height: 1.3)),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                  ),
                ],
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (insight.quality != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: colors.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: colors.accent.withValues(alpha: 0.32)),
                        ),
                        child: Text(
                          insight.quality!,
                          style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 9.8, fontWeight: FontWeight.w800),
                        ),
                      ),
                    if (insight.cached)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: colors.accentAlt.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: colors.accentAlt.withValues(alpha: 0.32)),
                        ),
                        child: Text(
                          'CACHED',
                          style: context.texts.labelSmall?.copyWith(color: colors.accentAlt, fontSize: 9.2, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                      ),
                    if (insight.seeds != null)
                      Text('👤 ${insight.seeds}', style: context.texts.labelSmall?.copyWith(color: colors.muted, fontSize: 10.5)),
                    if (insight.sizeGb != null)
                      Text('${insight.sizeGb!.toStringAsFixed(1)} GB', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                    if (!stream.playable)
                      Text('torrent', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              if (onDownload != null)
                GlassIconButton(icon: Icons.download_rounded, size: 34, iconSize: 16, tooltip: 'Download', onTap: onDownload),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  stream.playable ? Icons.play_circle_fill_rounded : Icons.cloud_outlined,
                  color: stream.playable ? colors.accent : colors.mutedDim,
                  size: 28,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
