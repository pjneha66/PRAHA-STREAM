import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';
import '../widgets/pressable.dart';

const List<String> _profileEmojis = ['🦉', '🎬', '🎮', '🎧', '🌙', '🔥', '🌸', '🚀', '🐱', '🐺', '🍿', '⭐'];

/// Profiles and their PINs: switch profiles, create new ones, edit names and
/// avatars, and set or clear a 4–8 digit PIN per profile.
class ProfilesScreen extends StatelessWidget {
  const ProfilesScreen({super.key});

  Future<void> _select(BuildContext context, ProfileInfo profile) async {
    final app = context.read<AppState>();
    final navigator = Navigator.of(context);
    if (profile.id == app.profile.id) {
      if (app.locked) {
        final pin = await _askPinDialog(context, profile);
        if (pin != null && context.mounted) app.unlockWithPin(pin);
      }
      return;
    }
    if (profile.hasPin) {
      final pin = await _askPinDialog(context, profile);
      if (pin == null) return;
      app.switchProfile(profile.id, unlocked: true);
    } else {
      app.switchProfile(profile.id, unlocked: true);
    }
    navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _create(BuildContext context) async {
    final app = context.read<AppState>();
    final result = await showDialog<({String name, String emoji, String pin})>(
      context: context,
      builder: (context) => const _ProfileEditorDialog(title: 'New profile', name: '', emoji: '🦉', pin: ''),
    );
    if (result == null) return;
    final id = app.createProfile(result.name, emoji: result.emoji);
    if (result.pin.isNotEmpty) app.setProfilePin(id, result.pin);
  }

  Future<void> _edit(BuildContext context, ProfileInfo profile) async {
    final app = context.read<AppState>();
    final result = await showDialog<({String name, String emoji, String pin, bool clearPin})>(
      context: context,
      builder: (context) => _ProfileEditorDialog(
        title: 'Edit profile',
        name: profile.name,
        emoji: profile.emoji,
        pin: '',
        hasPin: profile.hasPin,
        editing: true,
      ),
    );
    if (result == null) return;
    app.updateProfile(profile.id, name: result.name, emoji: result.emoji);
    if (result.clearPin) {
      app.setProfilePin(profile.id, '');
    } else if (result.pin.isNotEmpty) {
      app.setProfilePin(profile.id, result.pin);
    }
  }

  Future<void> _delete(BuildContext context, ProfileInfo profile) async {
    final app = context.read<AppState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Delete “${profile.name}”?', style: context.texts.titleLarge),
          content: Text(
            'Its watchlist, progress, sources and settings are removed from this device. This cannot be undone.',
            style: context.texts.bodyMedium,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('Delete', style: context.texts.labelLarge?.copyWith(color: colors.danger)),
            ),
          ],
        );
      },
    );
    if (confirmed ?? false) app.deleteProfile(profile.id);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final colors = context.praha;
    final topInset = MediaQuery.paddingOf(context).top;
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
                        Text('Profiles', style: context.texts.headlineMedium?.copyWith(fontSize: 24)),
                        Text(
                          'Each profile keeps its own library, sources and PIN',
                          style: context.texts.bodySmall?.copyWith(color: colors.muted),
                        ),
                      ],
                    ),
                  ),
                  GlassIconButton(icon: Icons.add_rounded, size: 40, iconSize: 20, tooltip: 'New profile', onTap: () => _create(context)),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 18, PrahaSpace.pageH, 40),
                itemCount: app.profiles.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final profile = app.profiles[index];
                  final active = profile.id == app.profile.id;
                  return GlassCard(
                    padding: const EdgeInsets.all(14),
                    radius: 22,
                    onTap: () => _select(context, profile),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            gradient: LinearGradient(
                              colors: [colors.accent.withValues(alpha: 0.26), colors.accentAlt.withValues(alpha: 0.14)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            border: Border.all(color: colors.accent.withValues(alpha: active ? 0.7 : 0.28)),
                          ),
                          child: Text(profile.emoji, style: const TextStyle(fontSize: 25)),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      profile.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.titleMedium?.copyWith(fontSize: 15.5),
                                    ),
                                  ),
                                  if (active) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: colors.accent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        'ACTIVE',
                                        style: context.texts.labelSmall?.copyWith(color: colors.accent, fontSize: 8.6, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(
                                    profile.hasPin ? Icons.lock_rounded : Icons.lock_open_rounded,
                                    size: 12,
                                    color: colors.mutedDim,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    profile.hasPin ? 'PIN protected' : 'No PIN',
                                    style: context.texts.labelSmall?.copyWith(color: colors.mutedDim, fontSize: 10.6),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        GlassIconButton(
                          icon: Icons.edit_rounded,
                          size: 34,
                          iconSize: 15,
                          tooltip: 'Edit',
                          onTap: () => _edit(context, profile),
                        ),
                        if (profile.id != AppState.defaultProfileId) ...[
                          const SizedBox(width: 4),
                          GlassIconButton(
                            icon: Icons.delete_outline_rounded,
                            size: 34,
                            iconSize: 16,
                            tooltip: 'Delete',
                            onTap: () => _delete(context, profile),
                          ),
                        ],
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

/// Asks for a profile's PIN. Returns the PIN when it matches, or null when the
/// dialog is dismissed. With no PIN set, returns an empty PIN.
Future<String?> _askPinDialog(BuildContext context, ProfileInfo profile) async {
  if (!profile.hasPin) return '';
  final app = context.read<AppState>();
  final colors = context.praha;
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      String? error;
      return StatefulBuilder(builder: (context, setState) {
        void submit() {
          final pin = controller.text.trim();
          if (pin.length < 4) {
            setState(() => error = 'Enter the ${profile.name} PIN.');
            return;
          }
          if (app.verifyProfilePin(profile.id, pin)) {
            Navigator.of(context).pop(pin);
          } else {
            setState(() {
              error = 'Incorrect PIN';
              controller.clear();
            });
          }
        }

        return AlertDialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Row(
            children: [
              Text(profile.emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(child: Text('Unlock ${profile.name}', style: context.texts.titleLarge?.copyWith(fontSize: 18))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                onSubmitted: (_) => submit(),
                style: context.texts.bodyLarge?.copyWith(fontSize: 16, letterSpacing: 4),
                decoration: InputDecoration(
                  counterText: '',
                  filled: true,
                  fillColor: colors.bgSoft,
                  hintText: '4–8 digit PIN',
                  hintStyle: context.texts.bodyMedium?.copyWith(color: colors.mutedDim, fontSize: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted)),
            ),
            TextButton(
              onPressed: submit,
              child: Text('Unlock', style: context.texts.labelLarge?.copyWith(color: colors.accent)),
            ),
          ],
        );
      });
    },
  );
  return result;
}

class _ProfileEditorDialog extends StatefulWidget {
  const _ProfileEditorDialog({
    required this.title,
    required this.name,
    required this.emoji,
    required this.pin,
    this.hasPin = false,
    this.editing = false,
  });

  final String title;
  final String name;
  final String emoji;
  final String pin;
  final bool hasPin;
  final bool editing;

  @override
  State<_ProfileEditorDialog> createState() => _ProfileEditorDialogState();
}

class _ProfileEditorDialogState extends State<_ProfileEditorDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.name);
  late final TextEditingController _pin = TextEditingController();
  late String _emoji = widget.emoji;
  bool _clearPin = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the profile a name.');
      return;
    }
    final pin = _pin.text.trim();
    if (pin.isNotEmpty && (pin.length < 4 || pin.length > 8 || !RegExp(r'^\d+$').hasMatch(pin))) {
      setState(() => _error = 'A PIN is 4 to 8 digits.');
      return;
    }
    Navigator.of(context).pop((name: name, emoji: _emoji, pin: pin, clearPin: _clearPin));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    return AlertDialog(
      backgroundColor: colors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(widget.title, style: context.texts.titleLarge?.copyWith(fontSize: 19)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: !widget.editing,
              maxLength: 24,
              style: context.texts.bodyLarge?.copyWith(fontSize: 14),
              decoration: InputDecoration(
                counterText: '',
                labelText: 'Name',
                filled: true,
                fillColor: colors.bgSoft,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
              ),
            ),
            const SizedBox(height: 12),
            Text('Avatar', style: context.texts.labelMedium?.copyWith(color: colors.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final emoji in _profileEmojis)
                  Pressable(
                    onTap: () => setState(() => _emoji = emoji),
                    child: Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: _emoji == emoji ? colors.accent.withValues(alpha: 0.2) : colors.bgSoft,
                        border: Border.all(color: _emoji == emoji ? colors.accent : colors.line),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 19)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              style: context.texts.bodyLarge?.copyWith(fontSize: 14, letterSpacing: 3),
              decoration: InputDecoration(
                counterText: '',
                labelText: widget.hasPin ? 'New PIN (leave empty to keep)' : 'PIN (optional, 4–8 digits)',
                filled: true,
                fillColor: colors.bgSoft,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: colors.lineStrong)),
              ),
            ),
            if (widget.hasPin)
              Pressable(
                onTap: () => setState(() => _clearPin = !_clearPin),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        _clearPin ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                        size: 18,
                        color: _clearPin ? colors.accent : colors.muted,
                      ),
                      const SizedBox(width: 8),
                      Text('Remove the PIN', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                    ],
                  ),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: context.texts.bodySmall?.copyWith(color: colors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Cancel', style: context.texts.labelLarge?.copyWith(color: colors.muted)),
        ),
        TextButton(
          onPressed: _save,
          child: Text('Save', style: context.texts.labelLarge?.copyWith(color: colors.accent)),
        ),
      ],
    );
  }
}
