import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_state.dart';
import '../services/auto_update_service.dart';
import '../services/backup_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// Settings → Sync & backup: MDBList ratings/watchlist, Trakt and Simkl
/// scrobbling, full JSON backups and the Flutter-preview update checker.
class SyncBackupScreen extends StatefulWidget {
  const SyncBackupScreen({super.key});

  @override
  State<SyncBackupScreen> createState() => _SyncBackupScreenState();
}

class _SyncBackupScreenState extends State<SyncBackupScreen> {
  late final TextEditingController _mdblist;
  late final TextEditingController _traktToken;
  late final TextEditingController _traktClient;
  late final TextEditingController _simklToken;
  late final TextEditingController _simklClient;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<AppState>().settings;
    _mdblist = TextEditingController(text: settings.mdblistKey);
    _traktToken = TextEditingController(text: settings.traktToken);
    _traktClient = TextEditingController(text: settings.traktClientId);
    _simklToken = TextEditingController(text: settings.simklToken);
    _simklClient = TextEditingController(text: settings.simklClientId);
  }

  @override
  void dispose() {
    _mdblist.dispose();
    _traktToken.dispose();
    _traktClient.dispose();
    _simklToken.dispose();
    _simklClient.dispose();
    super.dispose();
  }

  Future<void> _exportBackup() async {
    final prefs = await SharedPreferences.getInstance();
    final json = BackupService.export(prefs);
    await Clipboard.setData(ClipboardData(text: json));
    String? path;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/praha-backup-${DateTime.now().millisecondsSinceEpoch}.json');
      await file.writeAsString(json, flush: true);
      path = file.path;
    } catch (_) {
      path = null;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(path == null ? 'Backup copied to the clipboard.' : 'Backup copied and saved to $path'),
    ));
  }

  Future<void> _importBackup() async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (context) {
        final colors = context.praha;
        return Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: colors.lineStrong)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Restore backup', style: context.texts.titleLarge),
                const SizedBox(height: 6),
                Text('Paste the backup JSON. This replaces this profile set and its data.', style: context.texts.bodySmall),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: colors.bgSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.lineStrong),
                  ),
                  child: TextField(
                    controller: controller,
                    maxLines: 5,
                    style: context.texts.bodySmall?.copyWith(fontSize: 11.5),
                    decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.all(12), hintText: '{ "app": "praha-stream", … }'),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    GradientButton(label: 'Restore', height: 40, onTap: () => Navigator.of(context).pop(controller.text)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    controller.dispose();
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final profiles = BackupService.restore(prefs, raw);
      if (!mounted) return;
      context.read<AppState>().reloadFromPrefs();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backup restored — $profiles profile${profiles == 1 ? '' : 's'}.')));
    } on BackupException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _checkUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final app = context.read<AppState>();
    final service = AutoUpdateService();
    try {
      final info = await service.checkForUpdates(kAppVersion, channel: app.settings.updateChannel);
      if (!mounted) return;
      if (info == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not check for updates right now.')));
        return;
      }
      if (!info.hasUpdate) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You are on the latest ${app.settings.updateChannel} build (${info.latestVersion}).')));
        return;
      }
      final colors = context.praha;
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: colors.surfaceHigh,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: colors.lineStrong)),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Update ${info.latestVersion}', style: context.texts.titleLarge),
                const SizedBox(height: 4),
                Text('${info.releaseTitle} · you have $kAppVersion', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: SingleChildScrollView(child: Text(info.releaseNotes, style: context.texts.bodySmall?.copyWith(height: 1.45))),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Later')),
                    const SizedBox(width: 8),
                    GradientButton(
                      label: 'Download APK',
                      icon: Icons.download_rounded,
                      height: 42,
                      onTap: () async {
                        Navigator.of(context).pop();
                        final uri = Uri.tryParse(info.apkUrl);
                        if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      service.dispose();
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final app = context.watch<AppState>();
    final settings = app.settings;
    InputDecoration input(String label) => InputDecoration(
          labelText: label,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        );

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(PrahaSpace.pageH, 8, PrahaSpace.pageH, 40),
          children: [
            Row(
              children: [
                GlassIconButton(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Back'),
                const SizedBox(width: 12),
                Expanded(child: Text('Sync & backup', style: context.texts.headlineMedium?.copyWith(fontSize: 24))),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(title: 'MDBList', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Adds MDBList ratings (RT, Metacritic, Letterboxd…) and mirrors watchlist toggles into your account.', style: context.texts.bodySmall?.copyWith(color: colors.muted)),
                  const SizedBox(height: 12),
                  TextField(controller: _mdblist, obscureText: true, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('MDBList API key')),
                  const SizedBox(height: 10),
                  GradientButton(label: 'Save MDBList', icon: Icons.save_rounded, height: 42, onTap: () => app.setMdblistKey(_mdblist.text)),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Trakt.tv scrobbling', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                children: [
                  TextField(controller: _traktClient, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Trakt client id')),
                  const SizedBox(height: 10),
                  TextField(controller: _traktToken, obscureText: true, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Trakt access token')),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Simkl scrobbling', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                children: [
                  TextField(controller: _simklClient, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Simkl client id')),
                  const SizedBox(height: 10),
                  TextField(controller: _simklToken, obscureText: true, style: context.texts.bodyMedium?.copyWith(fontSize: 13), decoration: input('Simkl access token')),
                  const SizedBox(height: 10),
                  GradientButton(
                    label: 'Save sync',
                    icon: Icons.save_rounded,
                    height: 42,
                    onTap: () {
                      app.setSyncSettings(
                        traktToken: _traktToken.text,
                        traktClientId: _traktClient.text,
                        simklToken: _simklToken.text,
                        simklClientId: _simklClient.text,
                      );
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Scrobbling settings saved.')));
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Backup & restore', caps: true),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(Icons.upload_file_rounded, color: colors.accent),
                    title: Text('Export backup', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    subtitle: Text('Profiles, settings, watchlists, progress, sources', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                    onTap: _exportBackup,
                  ),
                  Divider(color: colors.line, height: 1, indent: 16),
                  ListTile(
                    leading: Icon(Icons.settings_backup_restore_rounded, color: colors.accent),
                    title: Text('Restore from JSON', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                    subtitle: Text('Paste a backup exported from PRAHA', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                    onTap: _importBackup,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Updates', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Channel', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      AuroraChip(label: 'Beta (previews)', selected: settings.updateChannel == 'beta', onTap: () => app.setUpdateChannel('beta')),
                      AuroraChip(label: 'Stable', selected: settings.updateChannel == 'stable', onTap: () => app.setUpdateChannel('stable')),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GradientButton(
                    label: _checkingUpdate ? 'Checking…' : 'Check for updates',
                    icon: Icons.system_update_rounded,
                    height: 42,
                    busy: _checkingUpdate,
                    onTap: _checkingUpdate ? null : _checkUpdate,
                  ),
                  const SizedBox(height: 8),
                  Text('You are on $kAppVersion (${settings.updateChannel}). Updates open the signed APK download from GitHub.', style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
