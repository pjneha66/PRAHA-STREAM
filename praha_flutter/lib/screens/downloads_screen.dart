import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/download_engine.dart';
import '../services/download_manager.dart';
import '../services/network_tools_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import '../widgets/remote_image.dart';
import 'player_screen.dart';

/// Downloads — Gopeed's engine decisions in Dart: a range per connection,
/// resume from the bytes on disk, a queue with a running limit, retry waits, a
/// live speed and time left. Files live in the app's documents folder.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  void _play(BuildContext context, DownloadTask task) {
    final path = task.filePath;
    if (path == null) return;
    Navigator.of(context).push(prahaRoute(PlayerScreen(
      queue: [
        PlaybackSource(
          url: path,
          mediaTitle: task.title,
          subtitle: task.subtitle,
          sourceName: 'Download',
        ),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<DownloadManager>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
    final tasks = manager.tasks;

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
                        Text('Downloads', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          'Multi-connection engine · files stay on this device',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 40),
                children: [
                  const _NativeDownloadsSection(),
                  if (tasks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: EmptyState(
                        icon: Icons.download_rounded,
                        title: 'Nothing downloaded yet',
                        message: 'Open any title, choose a source, and tap the download icon to save it for offline viewing.',
                      ),
                    )
                  else ...[
                    const SizedBox(height: 12),
                    for (final task in tasks) ...[
                      _DownloadTile(task: task, manager: manager, onPlay: () => _play(context, task)),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DownloadTile extends StatelessWidget {
  const _DownloadTile({required this.task, required this.manager, required this.onPlay});

  final DownloadTask task;
  final DownloadManager manager;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final reading = manager.readingFor(task);
    final active = task.state == DownloadState.running;
    final finished = isFinished(task.state);
    final playable = manager.isPlayable(task);
    final status = active
        ? '${taskLabel(task.state)} · ${formatBytes(task.doneBytes)} of ${task.totalBytes > 0 ? formatBytes(task.totalBytes) : '?'} · ${formatSpeed(reading.speed)} · ${formatEta(reading.eta)} left'
        : finished
            ? '${taskLabel(task.state)} · ${formatBytes(task.doneBytes)}${task.error != null ? ' · ${task.error}' : ''}'
            : '${taskLabel(task.state)} · ${formatBytes(task.doneBytes)}${task.totalBytes > 0 ? ' of ${formatBytes(task.totalBytes)}' : ''}';

    return GlassCard(
      padding: const EdgeInsets.all(12),
      radius: 20,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 54,
              height: 80,
              child: RemoteImage(url: task.posterUrl ?? '', fallbackIcon: Icons.movie_creation_outlined),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13)),
                if ((task.subtitle ?? '').isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(task.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                ],
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: task.state == DownloadState.done ? 1 : task.progress,
                    minHeight: 5,
                    backgroundColor: colors.surfaceHigh,
                    valueColor: AlwaysStoppedAnimation(task.state == DownloadState.error ? colors.danger : colors.accent),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  status,
                  style: context.texts.labelSmall?.copyWith(
                    color: task.state == DownloadState.error ? colors.danger : colors.mutedDim,
                    fontSize: 10.4,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (playable)
                      _ActionChip(icon: Icons.play_arrow_rounded, label: 'Play', onTap: onPlay),
                    if (task.state == DownloadState.running || task.state == DownloadState.queued || task.state == DownloadState.waiting)
                      _ActionChip(icon: Icons.pause_rounded, label: 'Pause', onTap: () => manager.pause(task.id)),
                    if (canResume(task.state))
                      _ActionChip(icon: Icons.refresh_rounded, label: 'Resume', onTap: () => manager.resume(task.id)),
                    _ActionChip(
                      icon: Icons.delete_outline_rounded,
                      label: 'Remove',
                      onTap: () => manager.cancel(task.id),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surfaceHigh.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: colors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: colors.accent),
            const SizedBox(width: 4),
            Text(label, style: context.texts.labelSmall?.copyWith(color: colors.text, fontSize: 10.5)),
          ],
        ),
      ),
    );
  }
}


/// Native multi-connection download queue (Hikari/native bridge): live
/// progress with play, pause/resume, share/export and remove actions.
class _NativeDownloadsSection extends StatefulWidget {
  const _NativeDownloadsSection();

  @override
  State<_NativeDownloadsSection> createState() => _NativeDownloadsSectionState();
}

class _NativeDownloadsSectionState extends State<_NativeDownloadsSection> {
  List<Map<String, dynamic>> _jobs = const [];
  final Map<String, Map<String, dynamic>> _status = {};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final jobs = await NetworkToolsService.nativeDownloads();
    if (!mounted) return;
    setState(() => _jobs = jobs);
    await _tick();
  }

  Future<void> _tick() async {
    if (_jobs.isEmpty) return;
    final next = <String, Map<String, dynamic>>{};
    for (final job in _jobs) {
      final id = '${job['id'] ?? ''}';
      if (id.isEmpty) continue;
      final status = await NetworkToolsService.downloadStatus(id);
      if (status != null) next[id] = status;
    }
    if (mounted) setState(() => _status.addAll(next));
  }

  Future<void> _action(String id, String action) async {
    await NetworkToolsService.downloadAction(id, action);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_jobs.isEmpty) return const SizedBox.shrink();
    final colors = context.praha;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Native downloads', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
        const SizedBox(height: 8),
        for (final job in _jobs) ...[
          Builder(builder: (context) {
            final id = '${job['id'] ?? ''}';
            final status = _status[id] ?? const <String, dynamic>{};
            final state = '${status['state'] ?? 'queued'}';
            final bytes = (status['bytes'] as num?)?.toInt() ?? 0;
            final total = (status['total'] as num?)?.toInt() ?? 0;
            return GlassCard(
              padding: const EdgeInsets.all(12),
              radius: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${job['title'] ?? 'Download'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 12.8)),
                  const SizedBox(height: 4),
                  Text(
                    total > 0 ? '$state · ${(bytes / 1048576).toStringAsFixed(1)} / ${(total / 1048576).toStringAsFixed(1)} MB' : state,
                    style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11),
                  ),
                  if (total > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: LinearProgressIndicator(value: (bytes / total).clamp(0.0, 1.0), minHeight: 3, backgroundColor: colors.surfaceHigh, color: colors.accent),
                    ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (state == 'complete') AuroraChip(label: 'Play', onTap: () => _action(id, 'play')),
                      if (state == 'queued' || state == 'downloading') AuroraChip(label: 'Pause', onTap: () => _action(id, 'pause')),
                      if (state == 'paused' || state == 'failed') AuroraChip(label: 'Resume', onTap: () => _action(id, 'resume')),
                      if (status['shareable'] == true) AuroraChip(label: 'Share', onTap: () => _action(id, 'share')),
                      if (status['canExport'] == true) AuroraChip(label: 'Export', onTap: () => _action(id, 'export')),
                      AuroraChip(label: 'Remove', onTap: () => _action(id, 'remove')),
                    ],
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
