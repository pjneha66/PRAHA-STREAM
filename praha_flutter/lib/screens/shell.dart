import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/global_audio.dart';
import '../theme/praha_theme.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';
import 'discover_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'live_tv_screen.dart';
import 'more_screen.dart';

class _TabItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  const _TabItem(this.label, this.icon, this.activeIcon);
}

const List<_TabItem> _tabs = [
  _TabItem('Home', Icons.home_outlined, Icons.home_rounded),
  _TabItem('Discover', Icons.explore_outlined, Icons.explore_rounded),
  _TabItem('Library', Icons.bookmark_outline_rounded, Icons.bookmark_rounded),
  _TabItem('Live TV', Icons.live_tv_outlined, Icons.live_tv_rounded),
  _TabItem('More', Icons.grid_view_outlined, Icons.grid_view_rounded),
];

/// The app frame: aurora backdrop, five tabs in a [IndexedStack] (state kept
/// per tab) and a floating glass navigation bar that becomes a side rail on
/// tablets and TVs.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _index = 0;
  late final List<Widget> _screens = [
    HomeScreen(onOpenTab: _select),
    const DiscoverScreen(),
    LibraryScreen(onDiscover: () => _select(1)),
    const LiveTvScreen(),
    MoreScreen(onOpenTab: _select),
  ];

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: colors.bg,
        systemNavigationBarDividerColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: colors.bg,
        body: Stack(
          children: [
            const Positioned.fill(child: AuroraBackground()),
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 860;
                  final content = IndexedStack(index: _index, children: _screens);
                  if (wide) {
                    return Row(
                      children: [
                        _SideRail(index: _index, onSelect: _select),
                        Expanded(child: content),
                      ],
                    );
                  }
                  final bottomInset = MediaQuery.paddingOf(context).bottom;
                  return Stack(
                    children: [
                      Positioned.fill(child: content),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 92 + bottomInset,
                        child: const MiniAudioBar(),
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 14 + bottomInset,
                        child: _BottomNav(index: _index, onSelect: _select),
                      ),
                    ],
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

class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: colors.lineStrong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(child: _NavButton(item: _tabs[i], active: i == index, onTap: () => onSelect(i))),
        ],
      ),
    );
  }
}

class _SideRail extends StatelessWidget {
  const _SideRail({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 20, 6, 20),
      child: Container(
        width: 86,
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: colors.lineStrong),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 30, offset: const Offset(0, 16)),
          ],
        ),
        child: Column(
          children: [
            const SizedBox(height: 20),
            const PrahaMark(size: 40),
            const SizedBox(height: 22),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _tabs.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _RailButton(item: _tabs[i], active: i == index, onTap: () => onSelect(i)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.active, required this.onTap});

  final _TabItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(19),
            gradient: active ? colors.accentGradient : null,
            boxShadow: active
                ? [
                    BoxShadow(
                      color: colors.accent.withValues(alpha: 0.3),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                active ? item.activeIcon : item.icon,
                size: 21,
                color: active ? colors.accentInk : colors.muted,
              ),
              const SizedBox(height: 2),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: context.texts.labelSmall?.copyWith(
                  fontSize: 9.2,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? colors.accentInk : colors.muted,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({required this.item, required this.active, required this.onTap});

  final _TabItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          width: 68,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: active ? colors.accentGradient : null,
            boxShadow: active
                ? [BoxShadow(color: colors.accent.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 6))]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(active ? item.activeIcon : item.icon, size: 22, color: active ? colors.accentInk : colors.muted),
              const SizedBox(height: 3),
              Text(
                item.label,
                style: context.texts.labelSmall?.copyWith(
                  fontSize: 9,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? colors.accentInk : colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// The app-wide audio bar: music, radio and audiobooks keep playing across
/// screens, with play/pause and close right above the bottom navigation.
class MiniAudioBar extends StatelessWidget {
  const MiniAudioBar({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return ListenableBuilder(
      listenable: GlobalAudio.instance,
      builder: (context, _) {
        final audio = GlobalAudio.instance;
        if (!audio.active) return const SizedBox.shrink();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceHigher.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.lineStrong),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 20, offset: const Offset(0, 8))],
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: colors.accent.withValues(alpha: 0.16)),
                child: Icon(audio.live ? Icons.radio_rounded : Icons.music_note_rounded, color: colors.accent, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(audio.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelMedium?.copyWith(fontSize: 12, fontWeight: FontWeight.w800)),
                    if (audio.subtitle != null && audio.subtitle!.isNotEmpty)
                      Text(audio.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 10.5)),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(audio.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: colors.accent, size: 22),
                onPressed: audio.toggle,
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: colors.muted, size: 18),
                onPressed: audio.stop,
              ),
            ],
          ),
        );
      },
    );
  }
}
