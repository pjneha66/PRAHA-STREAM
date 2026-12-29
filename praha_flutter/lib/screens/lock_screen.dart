import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../navigation.dart';
import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';
import 'profiles_screen.dart';

/// The lock screen for a PIN-protected profile: a keypad, dots for the digits
/// typed, and a way to switch to another profile.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  String _pin = '';
  String? _message;
  bool _checking = false;

  Future<void> _submit() async {
    if (_checking || _pin.length < 4) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    final app = context.read<AppState>();
    final ok = app.unlockWithPin(_pin);
    if (!mounted) return;
    if (ok) {
      setState(() => _checking = false);
      return;
    }
    setState(() {
      _checking = false;
      _message = 'Incorrect PIN';
      _pin = '';
    });
  }

  void _pressDigit(String digit) {
    if (_checking || _pin.length >= 8) return;
    setState(() {
      _pin += digit;
      _message = null;
    });
    if (_pin.length == 4) _submit();
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final profile = app.profile;
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: colors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuroraBackground(),
          SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, topInset + 34, 24, 30),
              child: Column(
                children: [
                  Container(
                    width: 92,
                    height: 92,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [colors.accent.withValues(alpha: 0.3), colors.accentAlt.withValues(alpha: 0.16)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      border: Border.all(color: colors.accent.withValues(alpha: 0.45)),
                      boxShadow: [BoxShadow(color: colors.accent.withValues(alpha: 0.25), blurRadius: 38)],
                    ),
                    child: Text(profile.emoji, style: const TextStyle(fontSize: 42)),
                  ),
                  const SizedBox(height: 18),
                  Text(profile.name, style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.lock_rounded, size: 13, color: colors.muted),
                      const SizedBox(width: 5),
                      Text('Enter your PIN to unlock', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 8; i += 1)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: i < _pin.length ? 14 : 10,
                          height: i < _pin.length ? 14 : 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _pin.length ? colors.accent : colors.surfaceHigher,
                            border: Border.all(color: i < _pin.length ? colors.accent : colors.lineStrong),
                            boxShadow: i < _pin.length ? [BoxShadow(color: colors.accent.withValues(alpha: 0.5), blurRadius: 10)] : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 22,
                    child: _checking
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(
                            _message ?? '',
                            style: context.texts.bodySmall?.copyWith(color: colors.danger),
                          ),
                  ),
                  const SizedBox(height: 8),
                  GlassCard(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    radius: 26,
                    child: Column(
                      children: [
                        for (final row in const [
                          ['1', '2', '3'],
                          ['4', '5', '6'],
                          ['7', '8', '9'],
                        ])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final digit in row)
                                  _PinKey(label: digit, onTap: () => _pressDigit(digit)),
                              ],
                            ),
                          ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _PinKey(
                              icon: Icons.backspace_outlined,
                              onTap: _backspace,
                              muted: true,
                            ),
                            _PinKey(label: '0', onTap: () => _pressDigit('0')),
                            _PinKey(
                              icon: Icons.lock_open_rounded,
                              onTap: _pin.length >= 4 && !_checking ? _submit : null,
                              accent: true,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Pressable(
                    onTap: () => Navigator.of(context).push(prahaRoute(const ProfilesScreen())),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Text(
                        app.profiles.length > 1 ? 'Switch profile' : 'Manage profiles & PIN',
                        style: context.texts.labelMedium?.copyWith(color: colors.accent),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinKey extends StatelessWidget {
  const _PinKey({this.label, this.icon, this.onTap, this.muted = false, this.accent = false});

  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool muted;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final disabled = onTap == null;
    return Pressable(
      onTap: onTap,
      scale: 0.92,
      child: Container(
        width: 70,
        height: 58,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: accent && !disabled ? colors.accent.withValues(alpha: 0.16) : colors.surfaceHigh.withValues(alpha: 0.72),
          border: Border.all(color: accent && !disabled ? colors.accent.withValues(alpha: 0.5) : colors.line),
        ),
        child: icon != null
            ? Icon(
                icon,
                size: 21,
                color: disabled ? colors.mutedDim.withValues(alpha: 0.5) : (accent ? colors.accent : (muted ? colors.muted : colors.text)),
              )
            : Text(
                label ?? '',
                style: context.texts.headlineSmall?.copyWith(fontSize: 22, color: colors.text),
              ),
      ),
    );
  }
}
