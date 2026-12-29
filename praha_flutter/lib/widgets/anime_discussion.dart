import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/media_item.dart';
import '../services/anime_core_service.dart';
import '../theme/praha_theme.dart';
import 'glass.dart';
import 'pressable.dart';
import 'remote_image.dart';

String _commentDate(String? value) {
  if (value == null || value.isEmpty) return '';
  final date = DateTime.tryParse(value);
  if (date == null) return '';
  final days = DateTime.now().difference(date).inDays;
  if (days < 1) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 30) return '${days}d ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[date.month - 1]} ${date.year}';
}

/// Anikura episode discussion. Comments are gathered by Anikura from
/// MyAnimeList forums, Anikoto and Reanime and remain the property of their
/// authors.
class AnimeDiscussionSection extends StatefulWidget {
  const AnimeDiscussionSection({super.key, required this.item, this.initialEpisode = 1, this.totalEpisodes = 0});

  final MediaItem item;
  final int initialEpisode;
  final int totalEpisodes;

  @override
  State<AnimeDiscussionSection> createState() => _AnimeDiscussionSectionState();
}

class _AnimeDiscussionSectionState extends State<AnimeDiscussionSection> {
  Map<String, dynamic>? _ids;
  bool _resolving = true;
  int _episode = 1;
  bool _loading = false;
  String? _error;
  AnikuraDiscussion _discussion = const AnikuraDiscussion();
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _episode = widget.initialEpisode < 1 ? 1 : widget.initialEpisode;
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolve());
  }

  bool _hasIds(Map<String, dynamic>? ids) =>
      ids != null && (ids['mal'] != null || ids['anilist'] != null || ids['tmdb'] != null || ids['id'] != null);

  Future<void> _resolve() async {
    Map<String, dynamic> ids = const {};
    try {
      ids = await AnimeCoreService.anikuraIds(widget.item);
    } catch (_) {
      ids = const {};
    }
    if (!_hasIds(ids)) {
      try {
        final match = await AnimeCoreService.findForMedia(widget.item);
        if (match != null) ids = await AnimeCoreService.anikuraIds(match);
      } catch (_) {
        // No match: the section explains what it needs.
      }
    }
    if (!mounted) return;
    setState(() {
      _ids = _hasIds(ids) ? ids : null;
      _resolving = false;
    });
    if (_ids != null) await _load();
  }

  Future<void> _load() async {
    final ids = _ids;
    if (ids == null) return;
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await AnimeCoreService.comments(ids, _episode, sort: 'top', limit: 12);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _discussion = result;
        _loading = false;
        if (result.comments.isEmpty) _error = 'Anikura has no discussion for this episode yet.';
      });
    } catch (error) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _discussion = const AnikuraDiscussion();
        _loading = false;
        _error = error.toString().replaceFirst('JsSandboxException: ', '').replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final totalEpisodes = widget.totalEpisodes;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.forum_rounded, size: 16, color: colors.accent),
              const SizedBox(width: 7),
              Expanded(child: Text('Episode discussion', style: context.texts.titleSmall?.copyWith(fontSize: 13.5))),
              Pressable(
                onTap: _episode > 1 ? () { setState(() => _episode -= 1); _load(); } : null,
                child: Icon(Icons.chevron_left_rounded, size: 20, color: _episode > 1 ? colors.text : colors.mutedDim),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text('Episode $_episode', style: context.texts.labelMedium?.copyWith(fontSize: 11.5)),
              ),
              Pressable(
                onTap: totalEpisodes > 0 && _episode >= totalEpisodes ? null : () { setState(() => _episode += 1); if (_ids != null) _load(); },
                child: Icon(Icons.chevron_right_rounded, size: 20, color: totalEpisodes > 0 && _episode >= totalEpisodes ? colors.mutedDim : colors.text),
              ),
              const SizedBox(width: 4),
              Pressable(
                onTap: _loading ? null : _load,
                child: Icon(Icons.refresh_rounded, size: 17, color: colors.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_resolving)
            Text('Matching this title against AniCore…', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5))
          else if (_ids == null)
            Text(
              'Anikura needs a MAL, AniList or TMDB id for this title. Open it from the Anime tab to load its discussion.',
              style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5),
            )
          else if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text('Loading comments from Anikura…', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                ],
              ),
            )
          else if (_discussion.comments.isEmpty)
            Text(_error ?? 'No comments yet.', style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5))
          else
            for (final comment in _discussion.comments) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipOval(
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: (comment.authorAvatar ?? '').isNotEmpty
                            ? RemoteImage(url: comment.authorAvatar!, fallbackIcon: Icons.person_rounded)
                            : Container(
                                color: colors.surfaceHigh,
                                alignment: Alignment.center,
                                child: Text(
                                  comment.authorName.isEmpty ? '?' : comment.authorName.substring(0, 1).toUpperCase(),
                                  style: context.texts.labelMedium?.copyWith(fontSize: 12, color: colors.accent),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  comment.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.texts.labelMedium?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(_commentDate(comment.createdAt), style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
                              if (comment.likeCount != null && comment.likeCount! > 0) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.favorite_rounded, size: 10, color: colors.mutedDim),
                                const SizedBox(width: 2),
                                Text('${comment.likeCount}', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
                              ],
                              if (comment.isReply) ...[
                                const SizedBox(width: 6),
                                Text('reply', style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10)),
                              ],
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(comment.body, style: context.texts.bodySmall?.copyWith(fontSize: 12, height: 1.45)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          if (_ids != null && !_resolving) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _discussion.total > 0
                        ? '${_discussion.total} comment${_discussion.total == 1 ? '' : 's'} · gathered by Anikura'
                        : 'Powered by Anikura',
                    style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.2),
                  ),
                ),
                Pressable(
                  onTap: () async {
                    final url = _discussion.seriesUrl ?? 'https://anikura.club';
                    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Open on Anikura', style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 10.5)),
                      const SizedBox(width: 4),
                      Icon(Icons.open_in_new_rounded, size: 11, color: colors.accent),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
