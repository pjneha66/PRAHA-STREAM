import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/network_tools_service.dart';
import '../theme/praha_theme.dart';
import '../widgets/glass.dart';

/// Settings → Network, DNS & VPN: choose the resolver the app's HTTP clients
/// use, test it, toggle the DNS-only VPN and inspect the loopback stream proxy.
class NetworkToolsScreen extends StatefulWidget {
  const NetworkToolsScreen({super.key});

  @override
  State<NetworkToolsScreen> createState() => _NetworkToolsScreenState();
}

class _NetworkToolsScreenState extends State<NetworkToolsScreen> {
  static const _providers = [
    (id: 'system', name: 'System DNS', server: ''),
    (id: 'cloudflare', name: 'Cloudflare', server: '1.1.1.1'),
    (id: 'google', name: 'Google', server: '8.8.8.8'),
    (id: 'adguard', name: 'AdGuard', server: '94.140.14.14'),
    (id: 'quad9', name: 'Quad9', server: '9.9.9.9'),
  ];

  String _provider = 'system';
  bool _fallback = true;
  bool _vpnOn = false;
  bool _busy = false;
  bool _testing = false;
  int _proxyPort = 0;
  Timer? _vpnPoll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _vpnPoll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final provider = prefs.getString('praha3.network.dns') ?? 'system';
    final fallback = prefs.getBool('praha3.network.dnsFallback') ?? true;
    final vpn = await NetworkToolsService.vpnStatus();
    final port = await NetworkToolsService.proxyPort();
    if (!mounted) return;
    setState(() {
      _provider = _providers.any((entry) => entry.id == provider) ? provider : 'system';
      _fallback = fallback;
      _vpnOn = vpn;
      _proxyPort = port;
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('praha3.network.dns', _provider);
    await prefs.setBool('praha3.network.dnsFallback', _fallback);
  }

  Future<void> _applyDns() async {
    setState(() => _busy = true);
    await _save();
    final ok = await NetworkToolsService.configureAppDns(_provider, _fallback);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? 'Encrypted DNS applied to the app’s clients.' : 'That DNS provider could not be configured.'),
    ));
  }

  Future<void> _testDns() async {
    if (_testing) return;
    setState(() => _testing = true);
    final ok = await NetworkToolsService.checkAppDns(_provider);
    if (!mounted) return;
    setState(() => _testing = false);
    final name = _providers.firstWhere((entry) => entry.id == _provider).name;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok ? '$name resolved example.com.' : '$name could not resolve example.com.'),
    ));
  }

  Future<void> _toggleVpn(bool value) async {
    final provider = _providers.firstWhere((entry) => entry.id == _provider);
    final dns = provider.server.isEmpty ? '1.1.1.1' : provider.server;
    setState(() {
      _vpnOn = value;
      _busy = true;
    });
    final immediate = await NetworkToolsService.setVpnEnabled(value, dns);
    if (!mounted) return;
    if (value) {
      if (immediate) {
        setState(() => _busy = false);
        return;
      }
      // The first enable shows Android's consent dialog; poll until the tunnel
      // reports active (or give up after a few seconds).
      var attempts = 0;
      _vpnPoll?.cancel();
      _vpnPoll = Timer.periodic(const Duration(milliseconds: 700), (timer) async {
        attempts++;
        final active = await NetworkToolsService.vpnStatus();
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (active || attempts >= 12) {
          timer.cancel();
          setState(() {
            _vpnOn = active;
            _busy = false;
          });
        }
      });
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.praha;
    final selected = _providers.firstWhere((entry) => entry.id == _provider);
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
                Expanded(child: Text('Network & DNS', style: context.texts.headlineMedium?.copyWith(fontSize: 24))),
              ],
            ),
            const SizedBox(height: 18),
            const SectionHeader(title: 'Encrypted DNS', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The app’s own clients resolve blocked sources through this DNS-over-HTTPS resolver. System DNS leaves resolution untouched.',
                    style: context.texts.bodySmall?.copyWith(color: colors.muted),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final provider in _providers)
                        AuroraChip(
                          label: provider.name,
                          selected: _provider == provider.id,
                          onTap: () => setState(() => _provider = provider.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Fall back to system DNS when encrypted DNS fails', style: context.texts.bodySmall?.copyWith(fontSize: 12)),
                      ),
                      Switch(value: _fallback, onChanged: (value) => setState(() => _fallback = value)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      GradientButton(
                        label: 'Apply DNS',
                        icon: Icons.dns_rounded,
                        height: 42,
                        busy: _busy && !_vpnOn && false,
                        onTap: _busy && !_vpnOn ? null : _applyDns,
                      ),
                      const SizedBox(width: 10),
                      GradientButton(
                        label: _testing ? 'Testing…' : 'Test',
                        icon: Icons.network_check_rounded,
                        height: 42,
                        muted: true,
                        busy: _testing,
                        onTap: _testing ? null : _testDns,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'DNS-only VPN', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Route DNS through PRAHA', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                            const SizedBox(height: 2),
                            Text(
                              'Only DNS queries go through the tunnel (${selected.server.isEmpty ? "1.1.1.1" : selected.server}); video and torrent traffic stays on your normal connection.',
                              style: context.texts.bodySmall?.copyWith(color: colors.mutedDim, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      Switch(value: _vpnOn, onChanged: _busy ? null : _toggleVpn),
                    ],
                  ),
                  if (_busy && _vpnOn)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'Stream proxy', caps: true),
            GlassCard(
              padding: const EdgeInsets.all(16),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Loopback header proxy', style: context.texts.titleSmall?.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 4),
                  Text(
                    _proxyPort > 0
                        ? 'Running on 127.0.0.1:$_proxyPort — injects Referer/Origin/User-Agent headers and rewrites HLS manifests.'
                        : 'Not running on this platform.',
                    style: context.texts.bodySmall?.copyWith(color: colors.muted, fontSize: 12),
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
