import 'package:material_ui/material_ui.dart';

import '../models/media_item.dart';
import '../navigation.dart';
import '../services/intro_service.dart';
import '../services/player_extras.dart';
import '../services/youtube_engine.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import 'embed_player_screen.dart';
import 'player_screen.dart';

class YtVideoItem {
  final String id;
  final String title;
  final String? channel;
  final String? channelId;
  final String? views;
  final String? published;
  final String? duration;
  final String? thumbnail;
  final bool live;

  const YtVideoItem({
    required this.id,
    required this.title,
    this.channel,
    this.channelId,
    this.views,
    this.published,
    this.duration,
    this.thumbnail,
    this.live = false,
  });

  static YtVideoItem? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) return null;
    return YtVideoItem(
      id: id,
      title: '${raw['title'] ?? 'YouTube video'}',
      channel: raw['channel'] as String?,
      channelId: raw['channelId'] as String?,
      views: raw['views'] as String?,
      published: raw['published'] as String?,
      duration: raw['duration'] as String?,
      thumbnail: raw['thumbnail'] as String?,
      live: raw['live'] == true,
    );
  }

  String get watchUrl => 'https://www.youtube.com/watch?v=$id';
  String get thumb => thumbnail ?? 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

class YtShelfItem {
  final String title;
  final List<YtVideoItem> videos;

  const YtShelfItem({required this.title, required this.videos});
}

MediaItem _youtubeMedia(String title, String thumbnail, String videoId, {String? overview}) => MediaItem(
      id: 0,
      type: MediaType.movie,
      title: title,
      overview: overview ?? '',
      posterUrlOverride: thumbnail,
      backdropUrlOverride: thumbnail,
      streamTypeOverride: 'youtube',
      stremioIdOverride: 'youtube:$videoId',
      genres: const ['YouTube'],
    );

/// Flow — YouTube's key-free InnerTube endpoints with Piped/Invidious mirrors
/// as the fallback, plus YouTube Music, channels and a direct player that
/// reuses PRAHA's own player.
class YoutubeFlowScreen extends StatefulWidget {
  const YoutubeFlowScreen({super.key});

  @override
  State<YoutubeFlowScreen> createState() => _YoutubeFlowScreenState();
}

class _YoutubeFlowScreenState extends State<YoutubeFlowScreen> {
  final TextEditingController _search = TextEditingController();
  int _mode = 0; // 0 = home, 1 = music
  bool _loading = true;
  bool _searching = false;
  String? _error;
  String _backend = 'youtube';
  List<YtShelfItem> _shelves = const [];
  List<YtVideoItem> _searchVideos = const [];
  List<Map<String, dynamic>> _searchChannels = const [];
  bool _hasSearched = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadHome());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadHome() async {
    setState(() {
      _loading = true;
      _error = null;
      _shelves = const [];
    });
    try {
      final response = _mode == 1 ? await YoutubeEngine.musicHome() : await YoutubeEngine.home();
      final data = response['data'];
      final shelves = <YtShelfItem>[];
      if (data is Map && data['shelves'] is List) {
        for (final shelf in data['shelves'] as List) {
          if (shelf is! Map) continue;
          final videos = <YtVideoItem>[];
          if (shelf['videos'] is List) {
            for (final video in shelf['videos'] as List) {
              final parsed = YtVideoItem.tryParse(video);
              if (parsed != null) videos.add(parsed);
            }
          }
          if (videos.isNotEmpty) {
            shelves.add(YtShelfItem(title: '${shelf['title'] ?? 'Videos'}', videos: videos));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _shelves = shelves;
        _backend = '${response['backend'] ?? 'youtube'}';
        _loading = false;
        if (shelves.isEmpty) _error = 'YouTube returned no recommendations. Try refreshing.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'YouTube and its mirrors could not be reached. ${error.toString().replaceFirst('JsSandboxException: ', '')}';
      });
    }
  }

  Future<void> _runSearch([String? value]) async {
    final query = (value ?? _search.text).trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
      _hasSearched = true;
      _searchVideos = const [];
      _searchChannels = const [];
    });
    try {
      final response = _mode == 1 ? await YoutubeEngine.musicSearch(query) : await YoutubeEngine.search(query);
      final data = response['data'];
      final videos = <YtVideoItem>[];
      final channels = <Map<String, dynamic>>[];
      if (data is Map) {
        if (data['videos'] is List) {
          for (final entry in data['videos'] as List) {
            final parsed = YtVideoItem.tryParse(entry);
            if (parsed != null) videos.add(parsed);
          }
        }
        if (data['channels'] is List) {
          for (final entry in data['channels'] as List) {
            if (entry is Map) channels.add(Map<String, dynamic>.from(entry));
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _searchVideos = videos;
        _searchChannels = channels;
        _backend = '${response['backend'] ?? 'youtube'}';
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = 'YouTube search could not be reached right now.';
      });
    }
  }

  void _clearSearch() {
    _search.clear();
    setState(() {
      _hasSearched = false;
      _searchVideos = const [];
      _searchChannels = const [];
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Flow', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          'YouTube & Music · ${_backend == 'mirror' ? 'mirror' : 'direct'}',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: _loading ? null : () {
                    if (_hasSearched) {
                      _runSearch();
                    } else {
                      _loadHome();
                    }
                  }),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  AuroraChip(
                    label: 'Home',
                    selected: _mode == 0,
                    onTap: () {
                      if (_mode == 0) return;
                      setState(() => _mode = 0);
                      _clearSearch();
                      _loadHome();
                    },
                  ),
                  const SizedBox(width: 8),
                  AuroraChip(
                    label: 'Music',
                    selected: _mode == 1,
                    onTap: () {
                      if (_mode == 1) return;
                      setState(() => _mode = 1);
                      _clearSearch();
                      _loadHome();
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.line),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Icon(Icons.search_rounded, size: 19, color: colors.mutedDim),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _search,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _runSearch,
                        style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: _mode == 1 ? 'Search music' : 'Search YouTube',
                          hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                        ),
                      ),
                    ),
                    if (_search.text.isNotEmpty)
                      IconButton(icon: Icon(Icons.close_rounded, size: 18, color: colors.muted), onPressed: _clearSearch),
                  ],
                ),
              ),
            ),
            Expanded(child: _buildBody(colors)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PrahaColors colors) {
    if (_loading || _searching) return const Center(child: CircularProgressIndicator(strokeWidth: 2.4));
    if (_error != null && !_hasSearched) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
        children: [
          EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'YouTube is unreachable',
            message: _error!,
            action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _loadHome),
          ),
        ],
      );
    }
    if (_hasSearched) return _buildSearchResults(colors);
    if (_shelves.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
        children: [
          EmptyState(
            icon: Icons.video_library_rounded,
            title: 'Nothing to show',
            message: _error ?? 'YouTube did not return any videos.',
            action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _loadHome),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 34),
      itemCount: _shelves.length,
      itemBuilder: (context, index) {
        final shelf = _shelves[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 8),
              child: Text(shelf.title, style: context.texts.titleMedium?.copyWith(fontSize: 15)),
            ),
            SizedBox(
              height: 172,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                itemCount: shelf.videos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, videoIndex) => _VideoCard(video: shelf.videos[videoIndex]),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchResults(PrahaColors colors) {
    if (_searchVideos.isEmpty && _searchChannels.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
        children: const [
          EmptyState(icon: Icons.search_off_rounded, title: 'No results', message: 'YouTube listed nothing for that search.'),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
      children: [
        if (_searchChannels.isNotEmpty) ...[
          Text('Channels', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
          const SizedBox(height: 8),
          SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _searchChannels.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final channel = _searchChannels[index];
                final id = '${channel['id'] ?? ''}';
                final name = '${channel['name'] ?? 'Channel'}';
                return GlassCard(
                  padding: const EdgeInsets.all(10),
                  radius: 18,
                  onTap: () {
                    if (id.isEmpty) return;
                    Navigator.of(context).push(prahaRoute(FlowChannelScreen(channelId: id, title: name)));
                  },
                  child: SizedBox(
                    width: 118,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: colors.accent.withValues(alpha: 0.16)),
                          child: Icon(Icons.person_rounded, color: colors.accent, size: 20),
                        ),
                        const SizedBox(height: 6),
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(fontSize: 11)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
        for (final video in _searchVideos) ...[
          _VideoRow(video: video),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({required this.video});
  final YtVideoItem video;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      scale: 0.97,
      onTap: () => Navigator.of(context).push(prahaRoute(FlowDetailScreen(videoId: video.id, fallbackTitle: video.title, fallbackThumbnail: video.thumb))),
      child: SizedBox(
        width: 214,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                RemoteImage(url: video.thumb, width: 214, height: 120, radius: BorderRadius.circular(15), fallbackIcon: Icons.smart_display_rounded),
                if (video.duration != null && video.duration!.isNotEmpty)
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(6)),
                      child: Text(video.duration!, style: context.texts.labelSmall?.copyWith(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                    ),
                  ),
                Positioned(
                  left: 7,
                  top: 7,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.5, height: 1.25)),
            const SizedBox(height: 3),
            Text(
              [video.channel ?? '', video.views ?? ''].where((part) => part.isNotEmpty).join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.8),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoRow extends StatelessWidget {
  const _VideoRow({required this.video});
  final YtVideoItem video;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 18,
      onTap: () => Navigator.of(context).push(prahaRoute(FlowDetailScreen(videoId: video.id, fallbackTitle: video.title, fallbackThumbnail: video.thumb))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              RemoteImage(url: video.thumb, width: 128, height: 74, radius: BorderRadius.circular(12), fallbackIcon: Icons.smart_display_rounded),
              if (video.duration != null && video.duration!.isNotEmpty)
                Positioned(
                  right: 5,
                  bottom: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(5)),
                    child: Text(video.duration!, style: context.texts.labelSmall?.copyWith(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8, height: 1.25)),
                const SizedBox(height: 4),
                Text(video.channel ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                const SizedBox(height: 2),
                Text(
                  [video.views ?? '', video.published ?? ''].where((part) => part.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One video: metadata, playback (direct stream or embed fallback), chapters,
/// dislikes, sponsor segments, comments, lyrics and related videos.
class FlowDetailScreen extends StatefulWidget {
  const FlowDetailScreen({super.key, required this.videoId, this.fallbackTitle, this.fallbackThumbnail});

  final String videoId;
  final String? fallbackTitle;
  final String? fallbackThumbnail;

  @override
  State<FlowDetailScreen> createState() => _FlowDetailScreenState();
}

class _FlowDetailScreenState extends State<FlowDetailScreen> {
  Map<String, dynamic>? _detail;
  Map<String, dynamic> _extras = const {};
  Map<String, dynamic>? _lyrics;
  bool _loading = true;
  String? _error;
  String _backend = 'youtube';
  bool _showDescription = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await YoutubeEngine.detail(widget.videoId);
      final data = response['data'];
      if (!mounted) return;
      if (data is! Map) {
        setState(() {
          _loading = false;
          _error = 'YouTube returned no details for this video.';
        });
        return;
      }
      setState(() {
        _detail = Map<String, dynamic>.from(data);
        _backend = '${response['backend'] ?? 'youtube'}';
        _loading = false;
      });
      YoutubeEngine.extras(widget.videoId).then((extras) {
        if (mounted && extras.isNotEmpty) setState(() => _extras = extras);
      }).ignore();
      final title = '${_detail?['title'] ?? ''}';
      if (title.isNotEmpty) {
        YoutubeEngine.lyrics(title, channel: _detail?['channel'] as String?).then((lyrics) {
          if (mounted && lyrics != null) setState(() => _lyrics = lyrics);
        }).ignore();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'This video could not be loaded.';
      });
    }
  }

  void _play({bool embed = false}) {
    final detail = _detail;
    if (detail == null) return;
    final title = '${detail['title'] ?? widget.fallbackTitle ?? 'YouTube video'}';
    final thumbnail = '${detail['thumbnail'] ?? widget.fallbackThumbnail ?? ''}';
    final media = _youtubeMedia(title, thumbnail, widget.videoId, overview: '${detail['description'] ?? ''}');
    final playbackUrl = '${detail['playbackUrl'] ?? ''}';
    final embedUrl = '${detail['embedUrl'] ?? 'https://www.youtube.com/embed/${widget.videoId}'}';
    if (embed || playbackUrl.isEmpty) {
      Navigator.of(context).push(prahaRoute(EmbedPlayerScreen(media: media, providerName: 'YouTube', url: embedUrl)));
      return;
    }
    final chapters = <PlayerChapter>[];
    if (detail['chapters'] is List) {
      for (final entry in detail['chapters'] as List) {
        if (entry is Map && entry['start'] is num) {
          chapters.add(PlayerChapter(title: '${entry['title'] ?? 'Chapter'}', start: (entry['start'] as num).toDouble()));
        }
      }
    }
    final heat = <({double percent, double value})>[];
    final heatRaw = detail['heat'];
    if (heatRaw is Map && heatRaw['markers'] is List) {
      final durationMs = (heatRaw['durationMs'] as num?)?.toDouble() ?? 0;
      if (durationMs > 0) {
        for (final marker in heatRaw['markers'] as List) {
          if (marker is! Map) continue;
          final startMs = (marker['startMs'] as num?)?.toDouble();
          final intensity = (marker['intensity'] as num?)?.toDouble();
          if (startMs == null || intensity == null) continue;
          heat.add((percent: (startMs / durationMs * 100).clamp(0.0, 100.0), value: intensity.clamp(0.0, 1.0)));
        }
      }
    }
    final sponsors = <IntroSegment>[];
    if (_extras['sponsors'] is List) {
      for (final entry in _extras['sponsors'] as List) {
        if (entry is! Map) continue;
        final start = (entry['start'] as num?)?.toDouble();
        final end = (entry['end'] as num?)?.toDouble();
        if (start == null || end == null || end <= start) continue;
        sponsors.add(IntroSegment(start: start, end: end, label: 'Skip ${entry['category'] ?? 'sponsor'}'));
      }
    }
    final lyrics = <({double ms, String text})>[];
    final lyricLines = _lyrics?['lines'];
    if (lyricLines is List) {
      for (final entry in lyricLines) {
        if (entry is! Map) continue;
        final time = (entry['time'] as num?)?.toDouble();
        final text = '${entry['text'] ?? ''}'.trim();
        if (time == null || text.isEmpty) continue;
        lyrics.add((ms: time * 1000, text: text));
      }
      lyrics.sort((a, b) => a.ms.compareTo(b.ms));
    }
    Navigator.of(context).push(prahaRoute(PlayerScreen(
      queue: [
        PlaybackSource(
          url: playbackUrl,
          mediaTitle: title,
          subtitle: '${detail['channel'] ?? 'YouTube'} · ${_backend == 'mirror' ? 'Mirror' : 'Flow'}',
          sourceName: 'YouTube · Flow',
          media: media,
          chapters: chapters,
          heat: heat,
          sponsors: sponsors,
          lyrics: lyrics,
          headers: const {'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36'},
        ),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final detail = _detail;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
            : detail == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: EmptyState(
                        icon: Icons.smart_display_rounded,
                        title: 'Video unavailable',
                        message: _error ?? 'This video could not be loaded.',
                        action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
                      ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 34),
                    children: [
                      Row(
                        children: [
                          GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${detail['channel'] ?? 'YouTube'} · ${_backend == 'mirror' ? 'mirror' : 'direct'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.texts.bodySmall?.copyWith(color: colors.muted),
                            ),
                          ),
                          GlassIconButton(icon: Icons.refresh_rounded, tooltip: 'Refresh', onTap: _load),
                        ],
                      ),
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => _play(),
                        child: Stack(
                          children: [
                            RemoteImage(
                              url: '${detail['thumbnail'] ?? widget.fallbackThumbnail ?? ''}',
                              height: 190,
                              radius: BorderRadius.circular(20),
                              fallbackIcon: Icons.smart_display_rounded,
                            ),
                            Positioned.fill(
                              child: Center(
                                child: Container(
                                  width: 62,
                                  height: 62,
                                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.58), shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.35))),
                                  child: Icon(Icons.play_arrow_rounded, color: colors.accent, size: 34),
                                ),
                              ),
                            ),
                            if ('${detail['lengthSeconds'] ?? ''}'.isNotEmpty && detail['lengthSeconds'] is num)
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(7)),
                                  child: Text(_fmtSeconds((detail['lengthSeconds'] as num).toInt()), style: context.texts.labelSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 10.5)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('${detail['title'] ?? widget.fallbackTitle ?? ''}', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if ('${detail['views'] ?? ''}'.isNotEmpty) MetaTag(label: '${detail['views']}'),
                          if ('${detail['published'] ?? ''}'.isNotEmpty) MetaTag(label: '${detail['published']}'),
                          if ('${detail['likes'] ?? ''}'.isNotEmpty) MetaTag(label: '👍 ${detail['likes']}'),
                          if (_mostReplayed(detail) != null) MetaTag(label: 'Most replayed · ${_fmtSeconds(((detail['heat'] as Map)['markers'] as List).reduce((a, b) => (a['intensity'] ?? 0) >= (b['intensity'] ?? 0) ? a : b)['startMs'] ~/ 1000)}'),
                          if (_extras['dislikes'] is Map && _extras['dislikes']['dislikes'] != null)
                            MetaTag(label: '👎 ${_extras['dislikes']['dislikes']}'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          GradientButton(label: 'Play', icon: Icons.play_arrow_rounded, height: 42, onTap: () => _play()),
                          const SizedBox(width: 10),
                          GradientButton(label: 'Embed', icon: Icons.tv_rounded, height: 42, muted: true, onTap: () => _play(embed: true)),
                        ],
                      ),
                      if (detail['channelId'] is String && '${detail['channelId']}'.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        GlassCard(
                          padding: const EdgeInsets.all(12),
                          radius: 18,
                          onTap: () => Navigator.of(context).push(prahaRoute(FlowChannelScreen(
                            channelId: '${detail['channelId']}',
                            title: '${detail['channel'] ?? 'Channel'}',
                          ))),
                          child: Row(
                            children: [
                              Icon(Icons.account_circle_rounded, color: colors.accent, size: 28),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${detail['channel'] ?? 'Channel'}', style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                                    Text(
                                      '${detail['channelSubscribers'] ?? 'Open channel'}',
                                      style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, color: colors.muted),
                            ],
                          ),
                        ),
                      ],
                      if (detail['chapters'] is List && (detail['chapters'] as List).isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text('Chapters', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final chapter in detail['chapters'] as List)
                              if (chapter is Map)
                                MetaTag(label: '${_fmtSeconds(((chapter['start'] as num?) ?? 0).toInt())} · ${chapter['title'] ?? 'Chapter'}'),
                          ],
                        ),
                      ],
                      if ('${detail['description'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        GlassCard(
                          padding: const EdgeInsets.all(14),
                          radius: 18,
                          onTap: () => setState(() => _showDescription = !_showDescription),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text('Description', style: context.texts.titleSmall?.copyWith(fontSize: 13))),
                                  Icon(_showDescription ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: colors.muted, size: 20),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${detail['description']}',
                                maxLines: _showDescription ? null : 3,
                                overflow: _showDescription ? null : TextOverflow.ellipsis,
                                style: context.texts.bodySmall?.copyWith(color: colors.muted, height: 1.5, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (_extras['sponsors'] is List && (_extras['sponsors'] as List).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Sponsor segments', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final segment in _extras['sponsors'] as List)
                              if (segment is Map)
                                MetaTag(label: '${segment['category'] ?? 'sponsor'} · ${_fmtSeconds(((segment['start'] as num?) ?? 0).toInt())}–${_fmtSeconds(((segment['end'] as num?) ?? 0).toInt())}'),
                          ],
                        ),
                      ],
                      if (_lyrics != null && _lyrics!['lines'] is List) ...[
                        const SizedBox(height: 16),
                        Text('Lyrics', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        const SizedBox(height: 6),
                        GlassCard(
                          padding: const EdgeInsets.all(14),
                          radius: 18,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final line in (_lyrics!['lines'] as List).take(40))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text('${line is Map ? line['text'] ?? '' : line}', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 12)),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (detail['related'] is List && (detail['related'] as List).isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text('Up next', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        const SizedBox(height: 8),
                        for (final entry in (detail['related'] as List).take(15)) ...[
                          if (YtVideoItem.tryParse(entry) case final video?) ...[
                            _VideoRow(video: video),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ],
                      if (detail['comments'] is List && (detail['comments'] as List).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text('Comments', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                        const SizedBox(height: 8),
                        for (final entry in (detail['comments'] as List).take(10)) ...[
                          if (entry is Map)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text('${entry['author'] ?? 'Viewer'}', style: context.texts.labelMedium?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800)),
                                      const SizedBox(width: 6),
                                      Text('${entry['published'] ?? ''} · ${entry['likes'] ?? ''}', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 10.5)),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text('${entry['text'] ?? ''}', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 12, height: 1.4)),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ],
                  ),
      ),
    );
  }

  Map<String, dynamic>? _mostReplayed(Map<String, dynamic> detail) {
    final heat = detail['heat'];
    if (heat is! Map || heat['markers'] is! List) return null;
    final markers = (heat['markers'] as List).whereType<Map>().toList();
    if (markers.isEmpty) return null;
    var best = markers.first;
    var peak = (best['intensity'] as num?)?.toDouble() ?? 0;
    for (final marker in markers) {
      final value = (marker['intensity'] as num?)?.toDouble() ?? 0;
      if (value > peak) {
        peak = value;
        best = marker;
      }
    }
    return peak >= 0.05 ? Map<String, dynamic>.from(best) : null;
  }

  String _fmtSeconds(int total) {
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
  }
}

/// One channel's videos.
class FlowChannelScreen extends StatefulWidget {
  const FlowChannelScreen({super.key, required this.channelId, required this.title});

  final String channelId;
  final String title;

  @override
  State<FlowChannelScreen> createState() => _FlowChannelScreenState();
}

class _FlowChannelScreenState extends State<FlowChannelScreen> {
  bool _loading = true;
  String? _error;
  String _title = '';
  String? _subscribers;
  List<YtVideoItem> _videos = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await YoutubeEngine.channel(widget.channelId);
      final data = response['data'];
      if (!mounted) return;
      if (data is! Map) {
        setState(() {
          _loading = false;
          _error = 'This channel could not be loaded.';
        });
        return;
      }
      final videos = <YtVideoItem>[];
      if (data['videos'] is List) {
        for (final entry in data['videos'] as List) {
          final parsed = YtVideoItem.tryParse(entry);
          if (parsed != null) videos.add(parsed);
        }
      }
      setState(() {
        _title = '${data['title'] ?? widget.title}';
        _subscribers = data['subscribers'] as String?;
        _videos = videos;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'This channel could not be loaded.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(PrahaSpace.pageH, topInset > 0 ? 8 : 14, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title.isEmpty ? widget.title : _title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                        if (_subscribers != null && _subscribers!.isNotEmpty)
                          Text(_subscribers!, style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: EmptyState(
                              icon: Icons.person_off_rounded,
                              title: 'Channel unavailable',
                              message: _error!,
                              action: GradientButton(label: 'Retry', icon: Icons.refresh_rounded, onTap: _load),
                            ),
                          ),
                        )
                      : _videos.isEmpty
                          ? const Center(child: EmptyState(icon: Icons.video_library_rounded, title: 'No videos', message: 'This channel listed no videos.'))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
                              itemCount: _videos.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 10),
                              itemBuilder: (context, index) => _VideoRow(video: _videos[index]),
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
