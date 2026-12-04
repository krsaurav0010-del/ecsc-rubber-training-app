import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/content.dart';
import 'core/device.dart';
import 'core/license.dart';
import 'core/theme.dart';
import 'screens/access_screens.dart';
import 'screens/home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AcademyApp());
}

class AcademyApp extends StatelessWidget {
  const AcademyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Elastomer Academy',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const Gate(),
    );
  }
}

enum Phase { loading, blocked, update, activate, syncing, home, error }

/// Decides which screen may be shown, in this order:
/// safe device -> settings -> genuine app -> phone clock -> unlock code ->
/// not revoked / not expired -> recent online check -> content.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  Phase phase = Phase.loading;
  String message = '';
  String reason = '';
  AppConfig config = AppConfig({});
  bool online = false;
  String phoneId = '';
  License? license;
  Pack? pack;
  bool forceUpdate = false;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Re-check settings (revocation, new content) when the app comes back.
    if (s == AppLifecycleState.resumed && phase == Phase.home) _start(silent: true);
  }

  void _set(Phase p, [String m = '']) {
    if (!mounted) return;
    setState(() {
      phase = p;
      message = m;
    });
  }

  Future<int> _build() async => int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;

  Future<void> _start({bool silent = false}) async {
    if (_running) return;
    _running = true;
    try {
      await _run(silent);
    } finally {
      _running = false;
    }
  }

  Future<void> _run(bool silent) async {
    if (!silent) _set(Phase.loading);
    try {
      if (await Device.isCompromised()) {
        return _set(Phase.blocked, 'For content protection this app does not run on rooted phones or emulators.');
      }
    } catch (_) {}
    phoneId = await PhoneId.mine();

    // Settings, and the server's clock as trusted time.
    online = false;
    try {
      final (cfg, serverTime) = await Remote.fetch();
      config = cfg;
      online = true;
      await Store.markSeen(serverTime ?? DateTime.now().toUtc(), online: true);
    } catch (_) {
      config = await Store.cachedConfig() ?? config;
    }

    final build = await _build();
    if (online && config.minBuild > build) {
      forceUpdate = true;
      return _set(Phase.update);
    }
    final certs = config.allowedCerts;
    if (certs.isNotEmpty) {
      final mine = (await Device.certSha256()).toUpperCase();
      if (!certs.map((c) => c.toUpperCase()).contains(mine)) {
        return _set(Phase.blocked, 'This copy of the app is not genuine. Please install it from the official link.');
      }
    }

    // Phone clock: it may not go backwards past the latest time we have seen.
    final now = DateTime.now().toUtc();
    final seen = await Store.maxSeen();
    if (now.isBefore(seen.subtract(const Duration(hours: 6)))) {
      return _set(Phase.blocked,
          "Your phone's date and time look wrong. Turn on automatic date and time in Settings, then reopen the app.");
    }
    await Store.markSeen(now);
    final effectiveNow = now.isAfter(seen) ? now : seen;

    // Unlock code.
    final code = await Store.licenseCode();
    license = null;
    if (code != null) {
      final (lic, _) = await License.parse(code, phoneId);
      license = lic;
    }
    if (license == null) {
      await Store.wipePack();
      reason = code == null ? '' : 'invalid';
      return _set(Phase.activate);
    }
    if (config.revoked.contains(phoneId)) {
      await Store.wipeAll();
      license = null;
      return _set(Phase.blocked, 'Access on this phone has been stopped. Please contact support.');
    }
    if (license!.expiredAt(effectiveNow)) {
      await Store.wipePack();
      pack = null;
      reason = 'expired';
      return _set(Phase.activate);
    }

    // Must have been online recently, so revocations and expiry are enforced.
    final last = await Store.lastOnline();
    if (!online && (last == null || now.difference(last).inDays >= config.offlineDays)) {
      return _set(Phase.error, 'Please connect to the internet once to continue. This is needed every '
          '${config.offlineDays} days.');
    }

    await _loadContent(silent);
    if (pack == null) return;
    if (!silent && online && config.latestBuild > build) {
      forceUpdate = false;
      return _set(Phase.update);
    }
    _set(Phase.home);
  }

  Future<void> _loadContent(bool silent) async {
    final master = license!.master;
    final have = await Store.packVersion();
    final want = config.contentVersion;
    if (online && want > 0 && config.packUrl.isNotEmpty && (want != have || !await Store.hasPack())) {
      if (!silent) _set(Phase.syncing);
      try {
        final bytes = await Remote.download(config.packUrl);
        await Store.decrypt(bytes, master, want); // check before replacing the old pack
        await Store.savePack(bytes, want);
      } catch (_) {
        // keep whatever we had
      }
    }
    try {
      final p = await Store.open(master);
      if (p != null) {
        pack = p;
        return;
      }
    } catch (_) {
      await Store.wipePack();
    }
    pack = null;
    if (!silent) {
      _set(Phase.error,
          online ? 'Could not download the course content. Please try again.' : 'Connect to the internet to download the course content.');
    }
  }

  Future<void> _onUnlocked(License lic) async {
    await Store.saveLicense(lic.code);
    await _start();
  }

  @override
  Widget build(BuildContext context) {
    switch (phase) {
      case Phase.loading:
      case Phase.syncing:
        return LoadingScreen(text: phase == Phase.syncing ? 'Downloading your course…' : null);
      case Phase.blocked:
        return MessageScreen(
            icon: Icons.lock_outline, title: 'Not available', text: message, config: config, onRetry: _start);
      case Phase.error:
        return MessageScreen(
            icon: Icons.wifi_off, title: 'One more step', text: message, config: config, onRetry: _start);
      case Phase.update:
        return UpdateScreen(
            config: config,
            force: forceUpdate,
            onSkip: () => _set(pack != null ? Phase.home : Phase.loading));
      case Phase.activate:
        return ActivationScreen(config: config, phoneId: phoneId, reason: reason, onUnlocked: _onUnlocked);
      case Phase.home:
        return HomeShell(
          pack: pack!,
          config: config,
          license: license!,
          onNewCode: _onUnlocked,
        );
    }
  }
}
