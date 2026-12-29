import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../services/telegram_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import '../widgets/reveal.dart';
import '../widgets/shimmer.dart';
import 'player_screen.dart';
import 'telegram_account_panel.dart';

/// Telegram — public channel video previews from t.me: paste `@channel` or a
/// t.me link, browse its videos and play one in the app's player.
class TelegramScreen extends StatefulWidget {
  const TelegramScreen({super.key});

  @override
  State<TelegramScreen> createState() => _TelegramScreenState();
}

class _TelegramScreenState extends State<TelegramScreen> {
  final TelegramService _service = TelegramService();
  final TextEditingController _input = TextEditingController();

  TelegramLink? _link;
  TelegramPage? _page;
  bool _busy = false;
  bool _accountMode = false;
  String? _error;
  int _token = 0;

  @override
  void dispose() {
    _service.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _load({TelegramLink? target, int? before}) async {
    final link = target ?? TelegramService.telegramLink(_input.text);
    if (link == null) {
      setState(() => _error = 'Enter a public Telegram channel or a t.me link.');
      return;
    }
    final token = ++_token;
    setState(() {
      _busy = true;
      _error = null;
      if (before == null) {
        _link = link;
        _page = null;
      }
    });
    try {
      final page = await _service.load(link, before: before);
      if (!mounted || token != _token) return;
      setState(() {
        _busy = false;
        if (before != null && _page != null) {
          final seen = _page!.videos.map((v) => v.id).toSet();
          _page = TelegramPage(
            title: page.title,
            videos: [..._page!.videos, ...page.videos.where((v) => !seen.contains(v.id))],
            before: page.before,
            withheld: _page!.withheld + page.withheld,
          );
        } else {
          _page = page;
        }
      });
    } on TelegramException catch (error) {
      if (!mounted || token != _token) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted || token != _token) return;
      setState(() {
        _busy = false;
        _error = 'Telegram could not be loaded.';
      });
    }
  }

  void _openVideo(TelegramVideo video) {
    Navigator.of(context).push(prahaRoute(PlayerScreen(
      queue: [
        PlaybackSource(
          url: video.url,
          mediaTitle: video.title,
          subtitle: 'Telegram',
          sourceName: 'Telegram',
          headers: const {'Referer': 'https://t.me/'},
        ),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final page = _page;
    final saved = _link != null && app.telegramChannels.any((c) => c.toLowerCase() == _link!.channel.toLowerCase());

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        bottom: false,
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
                        Text('Telegram', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          _accountMode ? 'Your Telegram account · TDLib' : 'Public channel videos · t.me previews',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  AuroraChip(
                    label: 'Public channels',
                    selected: !_accountMode,
                    onTap: () => setState(() => _accountMode = false),
                  ),
                  const SizedBox(width: 8),
                  AuroraChip(
                    label: 'My Telegram',
                    selected: _accountMode,
                    onTap: () => setState(() => _accountMode = true),
                  ),
                ],
              ),
            ),
            if (_accountMode) const Expanded(child: TelegramAccountPanel()),
            if (!_accountMode) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.surface.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.line),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(Icons.alternate_email_rounded, size: 18, color: colors.mutedDim),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _input,
                              onSubmitted: (_) => _load(),
                              style: context.texts.bodyLarge?.copyWith(fontSize: 13.5),
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: '@channel or t.me link',
                                hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13.5),
                                contentPadding: const EdgeInsets.symmetric(vertical: 13),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GradientButton(
                    label: 'Browse',
                    height: 46,
                    busy: _busy,
                    onTap: _busy ? null : () => _load(),
                  ),
                ],
              ),
            ),
            if (app.telegramChannels.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: PrahaSpace.pageH),
                  itemCount: app.telegramChannels.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final channel = app.telegramChannels[index];
                    return AuroraChip(
                      label: '@$channel',
                      icon: Icons.telegram_rounded,
                      onTap: _busy ? null : () {
                        _input.text = '@$channel';
                        _load(target: TelegramLink(channel: channel));
                      },
                    );
                  },
                ),
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 10, PrahaSpace.pageH, 0),
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  radius: 16,
                  child: Row(
                    children: [
                      Icon(Icons.info_outline_rounded, size: 18, color: colors.danger),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_error!, style: context.texts.bodySmall)),
                    ],
                  ),
                ),
              ),
            if (page != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(page.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleMedium),
                          Text(
                            [
                              '@${_link?.channel ?? ''}',
                              '${page.videos.length} video${page.videos.length == 1 ? '' : 's'}',
                              if (page.withheld > 0) '${page.withheld} without preview',
                            ].join(' · '),
                            style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    Pressable(
                      scale: 0.85,
                      onTap: _link == null ? null : () {
                        final channel = _link!.channel;
                        if (saved) {
                          context.read<AppState>().removeTelegramChannel(channel);
                        } else {
                          context.read<AppState>().addTelegramChannel(channel);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined, color: saved ? colors.accent : colors.muted, size: 22),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Expanded(child: _buildBody(context, colors, page)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, PrahaColors colors, TelegramPage? page) {
    if (_busy && page == null) {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 30),
        itemCount: 5,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const ShimmerBox(height: 92, radius: 20),
      );
    }
    if (page == null) {
      return const EmptyState(
        icon: Icons.telegram_rounded,
        title: 'Browse a public channel',
        message: 'Paste an @channel name or a t.me link above. Each video it previews plays right here — nothing is downloaded.',
      );
    }
    if (page.videos.isEmpty) {
      return EmptyState(
        icon: Icons.video_library_rounded,
        title: 'No videos found',
        message: page.withheld > 0
            ? 'This channel has ${page.withheld} post(s) but none expose a preview video publicly.'
            : 'This channel lists no public videos in its preview.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 12, PrahaSpace.pageH, 34),
      children: [
        for (var i = 0; i < page.videos.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Reveal(
              index: i > 10 ? 10 : i,
              offsetY: 10,
              child: _VideoTile(video: page.videos[i], onTap: () => _openVideo(page.videos[i])),
            ),
          ),
        if (page.before > 0)
          GradientButton(
            label: _busy ? 'Loading…' : 'Load older videos',
            icon: Icons.expand_more_rounded,
            muted: true,
            expand: true,
            height: 46,
            busy: _busy,
            onTap: _busy ? null : () => _load(target: _link, before: page.before),
          ),
      ],
    );
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.video, required this.onTap});

  final TelegramVideo video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return GlassCard(
      padding: const EdgeInsets.all(10),
      radius: 20,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 120,
              height: 68,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RemoteImage(url: video.poster ?? '', fallbackIcon: Icons.play_circle_outline_rounded),
                  Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8, height: 1.3)),
                const SizedBox(height: 6),
                Text(
                  ['Post ${video.id}', if (video.duration.isNotEmpty) video.duration].join(' · '),
                  style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
