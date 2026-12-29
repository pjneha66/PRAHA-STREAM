import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/remote_image.dart';

/// A person's TMDB page: photo, birthday/place, short bio and "Known for".
class PersonScreen extends StatefulWidget {
  const PersonScreen({super.key, required this.personId, this.name});

  final int personId;
  final String? name;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen> {
  bool _loading = true;
  ({String name, String? profileUrl, String? birthday, String? placeOfBirth, String? biography, List<MediaItem> credits})? _person;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final tmdb = context.read<AppState>().tmdb;
    if (tmdb == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final person = await tmdb.getPerson(widget.personId);
      if (!mounted) return;
      setState(() {
        _person = person;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final person = _person;
    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.4))
            : person == null
                ? Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 0),
                        child: Row(children: [
                          GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                          const SizedBox(width: 12),
                          Expanded(child: Text(widget.name ?? 'Person', style: context.texts.titleLarge)),
                        ]),
                      ),
                      const Expanded(
                        child: Center(
                          child: EmptyState(icon: Icons.person_off_rounded, title: 'Person not found', message: 'TMDB person data is unavailable for this credit.'),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 34),
                    children: [
                      Row(children: [
                        GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                        const SizedBox(width: 12),
                        Expanded(child: Text(person.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleLarge)),
                      ]),
                      const SizedBox(height: 14),
                      GlassCard(
                        padding: const EdgeInsets.all(14),
                        radius: 22,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            RemoteImage(url: person.profileUrl ?? '', width: 96, height: 132, radius: BorderRadius.circular(14), fallbackIcon: Icons.person_rounded),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(person.name, style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                                  const SizedBox(height: 6),
                                  if (person.birthday != null && person.birthday!.isNotEmpty) MetaTag(label: person.birthday!),
                                  if (person.placeOfBirth != null && person.placeOfBirth!.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(person.placeOfBirth!, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5)),
                                  ],
                                  if (person.biography != null && person.biography!.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      person.biography!,
                                      maxLines: 6,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11.5, height: 1.45),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (person.credits.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text('Known for', style: context.texts.titleLarge?.copyWith(fontSize: 18)),
                        const SizedBox(height: 12),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.58,
                          ),
                          itemCount: person.credits.length,
                          itemBuilder: (context, index) => PosterCard(item: person.credits[index], revealIndex: index > 10 ? 10 : index),
                        ),
                      ],
                    ],
                  ),
      ),
    );
  }
}
