import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/media_item.dart';
import '../services/network_tools_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// In-app embed player: the React app's iframe providers, rendered in a
/// WebView with full-screen media playback.
class EmbedPlayerScreen extends StatefulWidget {
  const EmbedPlayerScreen({
    super.key,
    required this.media,
    required this.providerName,
    required this.url,
    this.season,
    this.episode,
  });

  final MediaItem media;
  final String providerName;
  final String url;
  final int? season;
  final int? episode;

  @override
  State<EmbedPlayerScreen> createState() => _EmbedPlayerScreenState();
}

class _EmbedPlayerScreenState extends State<EmbedPlayerScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (error) {
          // Sub-resource failures are common on embed hosts; only surface a
          // failure when the main document itself did not load.
          if (error.isForMainFrame == true && mounted) {
            setState(() {
              _loading = false;
              _error = 'The embed provider could not be reached.';
            });
          }
        },
      ))
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<void> _openExternally() async {
    final uri = Uri.tryParse(widget.url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final label = [
      widget.media.title,
      if (widget.season != null && widget.episode != null) 'S${widget.season} · E${widget.episode}',
    ].join(' · ');
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.arrow_back_rounded,
                    size: 38,
                    iconSize: 18,
                    tooltip: 'Back',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.providerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall),
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 11)),
                      ],
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.refresh_rounded,
                    size: 38,
                    iconSize: 18,
                    tooltip: 'Reload',
                    onTap: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      _controller.reload();
                    },
                  ),
                  const SizedBox(width: 6),
                  GlassIconButton(
                    icon: Icons.open_in_new_rounded,
                    size: 38,
                    iconSize: 18,
                    tooltip: 'Open in browser',
                    onTap: _openExternally,
                  ),
                  const SizedBox(width: 6),
                  GlassIconButton(
                    icon: Icons.shield_rounded,
                    size: 38,
                    iconSize: 18,
                    tooltip: 'Protected player',
                    onTap: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final opened = await NetworkToolsService.openProtectedEmbed(widget.url);
                      if (!opened) {
                        messenger.showSnackBar(
                          const SnackBar(content: Text('The protected player is available on Android with an HTTPS embed URL.')),
                        );
                      }
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  WebViewWidget(controller: _controller),
                  if (_loading)
                    const Center(child: CircularProgressIndicator())
                  else if (_error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.cloud_off_rounded, color: colors.muted, size: 34),
                            const SizedBox(height: 10),
                            Text(_error!, textAlign: TextAlign.center, style: context.texts.bodyMedium),
                            const SizedBox(height: 12),
                            GradientButton(label: 'Open in browser', icon: Icons.open_in_new_rounded, onTap: _openExternally),
                          ],
                        ),
                      ),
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
