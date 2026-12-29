import 'package:material_ui/material_ui.dart';

import '../navigation.dart';
import '../services/reading_saved.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/remote_image.dart';
import 'extra_reading_screen.dart';

/// Saved comics and manga from the extra reading sources.
class ReadingListScreen extends StatefulWidget {
  const ReadingListScreen({super.key});

  @override
  State<ReadingListScreen> createState() => _ReadingListScreenState();
}

class _ReadingListScreenState extends State<ReadingListScreen> {
  List<SavedReading> _saved = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final saved = await ReadingSavedService.list();
    if (!mounted) return;
    setState(() {
      _saved = saved;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
              child: Row(
                children: [
                  GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Reading list', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text('${_saved.length} saved title${_saved.length == 1 ? '' : 's'}', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
                  : _saved.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 30, PrahaSpace.pageH, 30),
                          children: const [
                            EmptyState(icon: Icons.bookmark_border_rounded, title: 'Nothing saved', message: 'Tap the bookmark on a comic or manga to keep it here.'),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 14, PrahaSpace.pageH, 34),
                          itemCount: _saved.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final entry = _saved[index];
                            return GlassCard(
                              padding: const EdgeInsets.all(10),
                              radius: 18,
                              onTap: () async {
                                await Navigator.of(context).push(prahaRoute(ExtraReadingDetailScreen(source: entry.source, title: entry.title)));
                                _load();
                              },
                              child: Row(
                                children: [
                                  RemoteImage(url: entry.title.poster ?? '', width: 50, height: 72, radius: BorderRadius.circular(9), fallbackIcon: Icons.auto_stories_rounded),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(entry.title.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                                        const SizedBox(height: 3),
                                        Text(entry.source, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(Icons.bookmark_remove_rounded, color: colors.accent, size: 20),
                                    tooltip: 'Remove',
                                    onPressed: () async {
                                      await ReadingSavedService.toggle(entry.source, entry.title);
                                      _load();
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
