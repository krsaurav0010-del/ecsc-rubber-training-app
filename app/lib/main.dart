import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/backend.dart';
import 'core/content.dart';
import 'core/device.dart';
import 'core/env.dart';
import 'core/theme.dart';
import 'screens/access_screens.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Env.configured) {
    await Firebase.initializeApp(options: Env.options);
  }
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

enum Phase { loading, blocked, update, login, locked, payment, pending, syncing, home, error }

/// Decides which screen the user may see, in this order:
/// safe device -> app version -> signed in -> this phone allowed -> paid -> content.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> with WidgetsBindingObserver {
  Phase phase = Phase.loading;
  String message = '';
  AppConfig config = AppConfig({});
  UserDoc user = UserDoc({});
  Pack? pack;
  String boundModel = '';
  String myDeviceId = '';
  bool forceUpdate = false;
  StreamSubscription? _authSub, _userSub, _cfgSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    _userSub?.cancel();
    _cfgSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed && phase == Phase.home) _sync(silent: true);
  }

  void _set(Phase p, [String m = '']) {
    if (!mounted) return;
    setState(() {
      phase = p;
      message = m;
    });
  }

  Future<void> _start() async {
    if (!Env.configured) {
      return _set(Phase.error, 'This build has no server settings. Rebuild it with the Firebase values (see the go-live guide).');
    }
    try {
      if (await Device.isCompromised()) {
        return _set(Phase.blocked, 'For content protection this app does not run on rooted phones or emulators.');
      }
    } catch (_) {}
    try {
      config = await Backend.config();
    } catch (_) {
      return _tryOffline();
    }
    final info = await PackageInfo.fromPlatform();
    final build = int.tryParse(info.buildNumber) ?? 0;
    if (config.minBuild > build) {
      forceUpdate = true;
      return _set(Phase.update);
    }
    final certs = config.allowedCerts;
    if (certs.isNotEmpty) {
      final mine = await Device.certSha256();
      if (!certs.map((c) => c.toUpperCase()).contains(mine.toUpperCase())) {
        return _set(Phase.blocked, 'This copy of the app is not genuine. Please install it from the official link.');
      }
    }
    _cfgSub = Backend.configStream().listen((c) => config = c);
    _authSub = Backend.auth.authStateChanges().listen(_onAuth);
  }

  Future<void> _tryOffline() async {
    final last = await PackStore.lastOnlineOk();
    final p = await PackStore.open().catchError((_) => null);
    if (FirebaseAuth.instance.currentUser != null && p != null && last != null &&
        DateTime.now().difference(last).inDays < config.offlineDays) {
      pack = p;
      return _set(Phase.home);
    }
    _set(Phase.error, 'Please connect to the internet to continue.');
  }

  Future<void> _onAuth(User? u) async {
    _userSub?.cancel();
    if (u == null) return _set(Phase.login);
    _set(Phase.loading);
    try {
      myDeviceId = await Device.id();
      await Backend.ensureUserDoc();
      final r = await Backend.registerDevice();
      if (r['result'] == 'locked') {
        boundModel = '${r['boundModel'] ?? ''}';
        _set(Phase.locked);
        // Keep listening: when the admin approves a move to this phone,
        // the bound device changes and the app opens by itself.
        _userSub = Backend.userStream().listen(_onUser);
        return;
      }
    } catch (e) {
      return _set(Phase.error, 'Could not reach the server. Check your internet and try again.');
    }
    _userSub = Backend.userStream().listen(_onUser);
  }

  void _onUser(UserDoc u) {
    final wasActive = user.status == 'active';
    user = u;
    final bound = u.d['deviceId'] as String?;
    if (myDeviceId.isNotEmpty && bound != null && bound.isNotEmpty && bound != myDeviceId) {
      PackStore.wipe();
      pack = null;
      boundModel = u.deviceModel;
      return _set(Phase.locked);
    }
    switch (u.status) {
      case 'pending':
        _set(Phase.pending);
        break;
      case 'suspended':
        PackStore.wipe();
        _set(Phase.blocked, 'Your subscription is suspended. Please contact support.');
        break;
      case 'active':
        if (u.expired) {
          PackStore.wipe();
          _set(Phase.payment, 'expired');
        } else if (!wasActive || pack == null) {
          _sync();
        }
        break;
      default:
        _set(Phase.payment, u.status == 'rejected' ? 'rejected' : '');
    }
  }

  bool _syncing = false;

  Future<void> _sync({bool silent = false}) async {
    // One sync at a time: the challenge nonce is single-use.
    if (_syncing) return;
    _syncing = true;
    try {
      await _syncOnce(silent);
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncOnce(bool silent) async {
    if (!silent) _set(Phase.syncing);
    try {
      await Backend.syncContent(config.contentVersion);
      final p = await PackStore.open();
      if (p == null) throw Exception('empty');
      pack = p;
      final info = await PackageInfo.fromPlatform();
      final build = int.tryParse(info.buildNumber) ?? 0;
      if (config.latestBuild > build && !silent) {
        forceUpdate = false;
        return _set(Phase.update);
      }
      _set(Phase.home);
    } on DeviceRevoked {
      pack = null;
      boundModel = '';
      return _set(Phase.locked);
    } catch (e) {
      if (silent) return;
      final p = await PackStore.open().catchError((_) => null);
      final last = await PackStore.lastOnlineOk();
      if (p != null && last != null && DateTime.now().difference(last).inDays < config.offlineDays) {
        pack = p;
        return _set(Phase.home);
      }
      _set(Phase.error, 'Could not load content. Check your internet and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (phase) {
      case Phase.loading:
      case Phase.syncing:
        return LoadingScreen(text: phase == Phase.syncing ? 'Preparing your content…' : null);
      case Phase.blocked:
        return MessageScreen(icon: Icons.lock_outline, title: 'Not available', text: message, config: config);
      case Phase.error:
        return MessageScreen(
            icon: Icons.wifi_off, title: 'Something went wrong', text: message, config: config, onRetry: _restart);
      case Phase.update:
        return UpdateScreen(
            config: config,
            force: forceUpdate,
            onSkip: () => _set(pack != null ? Phase.home : Phase.loading));
      case Phase.login:
        return LoginScreen(config: config);
      case Phase.locked:
        return LockedScreen(boundModel: boundModel, config: config);
      case Phase.payment:
        return PaymentScreen(config: config, user: user, reason: message);
      case Phase.pending:
        return PendingScreen(config: config, user: user);
      case Phase.home:
        return HomeShell(pack: pack!, config: config, user: user);
    }
  }

  void _restart() {
    _authSub?.cancel();
    _userSub?.cancel();
    _cfgSub?.cancel();
    _set(Phase.loading);
    _start();
  }
}
