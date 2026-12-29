import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/download_engine.dart';
import '../services/download_manager.dart';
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
              child: tasks.isEmpty
                  ? const EmptyState(
                      icon: Icons.download_rounded,
                      title: 'Nothing downloaded yet',
                      message: 'Open any title, choose a source, and tap the download icon to save it for offline viewing.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 16, PrahaSpace.pageH, 40),
                      itemCount: tasks.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => _DownloadTile(
                        task: tasks[index],
                        manager: manager,
                        onPlay: () => _play(context, tasks[index]),
                      ),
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
