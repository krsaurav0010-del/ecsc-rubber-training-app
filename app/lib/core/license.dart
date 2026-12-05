import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'content.dart';
import 'device.dart';

/// No-server licensing.
///
/// * Each phone has a Phone ID (from ANDROID_ID, which survives reinstalls).
/// * The admin tool signs an unlock code for one Phone ID with an Ed25519
///   private key that never leaves the admin's device. The app only holds the
///   public key, so it can check codes but cannot make them.
/// * The code also carries the content master key, wrapped for that phone.
///   Content packs are AES-256-GCM encrypted with a key derived from it.
/// * Settings (price, QR, notices, revoked phones, latest content) come from a
///   public JSON file. The app must reach it at least every `offlineDays`.
class Env {
  static const configUrl = String.fromEnvironment('CONFIG_URL',
      defaultValue:
          'https://raw.githubusercontent.com/krsaurav0010-del/ecsc-rubber-training-app/academy-data/config.json');

  /// Version of the encrypted course pack built into the app (assets/pack.bin).
  static const bundledPackVersion = 4;

  /// Ed25519 public key of the admin tool (base64, 32 bytes).
  static const publicKey = String.fromEnvironment('LICENSE_PUBLIC_KEY',
      defaultValue: '07fJbVMRfAOLms9tFqXwman3YmOS5MVQehnmxa8jRGc=');
}

final _epoch = DateTime.utc(2026, 1, 1);
DateTime dayToDate(int d) => _epoch.add(Duration(days: d));

class AppConfig {
  final Map<String, dynamic> d;
  AppConfig(this.d);
  String _s(String k, [String def = '']) => (d[k] ?? def).toString();
  int _i(String k, [int def = 0]) => (d[k] as num?)?.toInt() ?? def;

  String get appName => _s('appName', 'Elastomer Academy');
  String get price => _s('price');
  String get upiId => _s('upiId', 'sauravd.d55-1@okhdfcbank');
  String get qrUrl => _s('qrUrl');
  String get whatsapp => _s('whatsapp', '917726013718').replaceAll(RegExp(r'[^0-9]'), '');
  String get support => _s('support');
  String get notice => _s('notice');
  String get plans => _s('plans');
  int get latestBuild => _i('latestBuild');
  int get minBuild => _i('minBuild');
  String get apkUrl => _s('apkUrl');
  int get contentVersion => _i('contentVersion');
  String get packUrl => _s('packUrl');
  int get offlineDays => _i('offlineDays', 30);
  List<String> get allowedCerts =>
      List<String>.from(d['allowedCerts'] ?? const []).where((e) => e.trim().isNotEmpty).toList();
  Set<String> get revoked => List<String>.from(d['revoked'] ?? const []).map((e) => e.trim().toUpperCase()).toSet();
}

class License {
  final String code, phoneId, name;
  final int issued, expiry; // days since 2026-01-01; expiry 0xFFFF = no expiry
  final List<int> master;
  License._(this.code, this.phoneId, this.name, this.issued, this.expiry, this.master);

  bool get lifetime => expiry == 0xFFFF;
  DateTime? get expiresAt => lifetime ? null : dayToDate(expiry + 1);
  bool expiredAt(DateTime now) => !lifetime && !now.toUtc().isBefore(expiresAt!);

  static final _codeRe = RegExp(r'EA1\.[A-Za-z0-9_\-]{80,}');

  /// Finds and checks a code anywhere in pasted text. Returns null and a reason on failure.
  static Future<(License?, String)> parse(String text, String myPhoneId) async {
    final m = _codeRe.firstMatch(text);
    if (m == null) return (null, 'No unlock code found. Paste the whole code you received.');
    final code = m.group(0)!;
    List<int> raw;
    try {
      raw = base64Url.decode(base64Url.normalize(code.substring(4)));
    } catch (_) {
      return (null, 'This code is damaged. Copy it again.');
    }
    if (raw.length < 1 + 6 + 2 + 2 + 1 + 32 + 64 || raw[0] != 1) {
      return (null, 'This code is not valid.');
    }
    final payload = raw.sublist(0, raw.length - 64);
    final sig = raw.sublist(raw.length - 64);
    final ok = await Ed25519().verify(payload,
        signature: Signature(sig,
            publicKey: SimplePublicKey(base64.decode(Env.publicKey), type: KeyPairType.ed25519)));
    if (!ok) return (null, 'This code is not valid.');
    var p = 1;
    final id = payload.sublist(p, p + 6);
    p += 6;
    final issued = payload[p] << 8 | payload[p + 1];
    p += 2;
    final expiry = payload[p] << 8 | payload[p + 1];
    p += 2;
    final nameLen = payload[p];
    p += 1;
    if (payload.length != p + nameLen + 32) return (null, 'This code is not valid.');
    final name = utf8.decode(payload.sublist(p, p + nameLen), allowMalformed: true);
    p += nameLen;
    final wrapped = payload.sublist(p, p + 32);
    final phoneId = PhoneId.format(id);
    if (phoneId != myPhoneId) {
      return (null, 'This code was made for another phone ($phoneId). This phone is $myPhoneId.');
    }
    final wrapKey = (await Sha256().hash([...utf8.encode('ea-wrap-v1'), ...id, payload[7], payload[8]])).bytes;
    final master = List<int>.generate(32, (i) => wrapped[i] ^ wrapKey[i]);
    return (License._(code, phoneId, name, issued, expiry, master), '');
  }
}

class PhoneId {
  static const _alpha = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no I, O, 0, 1

  static String format(List<int> b) {
    var bits = 0, val = 0;
    final out = StringBuffer();
    for (final x in b) {
      val = (val << 8) | x;
      bits += 8;
      while (bits >= 5) {
        out.write(_alpha[(val >> (bits - 5)) & 31]);
        bits -= 5;
      }
      val &= (1 << bits) - 1;
    }
    if (bits > 0) out.write(_alpha[(val << (5 - bits)) & 31]);
    final s = out.toString(); // 10 characters for 6 bytes
    return '${s.substring(0, 5)}-${s.substring(5)}';
  }

  static String? _cached;
  static Future<String> mine() async {
    if (_cached != null) return _cached!;
    final aid = await Device.id();
    final h = await Sha256().hash(utf8.encode('ea-id-v1|$aid'));
    return _cached = format(h.bytes.sublist(0, 6));
  }
}

/// Everything kept on the phone. The content file is encrypted; the licence
/// and timestamps are in the Android Keystore-backed secure storage.
class Store {
  static const _s = FlutterSecureStorage();

  static Future<String?> licenseCode() => _s.read(key: 'license');
  static Future<void> saveLicense(String code) => _s.write(key: 'license', value: code);

  static Future<int> _int(String k) async => int.tryParse(await _s.read(key: k) ?? '') ?? 0;
  static Future<DateTime?> lastOnline() async {
    final v = await _int('last_online');
    return v == 0 ? null : DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
  }

  static Future<DateTime> maxSeen() async => DateTime.fromMillisecondsSinceEpoch(await _int('max_seen'), isUtc: true);

  static Future<void> markSeen(DateTime t, {bool online = false}) async {
    final ms = t.toUtc().millisecondsSinceEpoch;
    if (ms > await _int('max_seen')) await _s.write(key: 'max_seen', value: '$ms');
    if (online) await _s.write(key: 'last_online', value: '$ms');
  }

  static Future<AppConfig?> cachedConfig() async {
    final s = await _s.read(key: 'config');
    if (s == null) return null;
    try {
      return AppConfig(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> cacheConfig(String json) => _s.write(key: 'config', value: json);

  static Future<int> packVersion() => _int('pack_version');

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/content.bin');

  static Future<bool> hasPack() async => (await _file()).exists();

  static Future<void> savePack(List<int> bytes, int version) async {
    await (await _file()).writeAsBytes(bytes, flush: true);
    await _s.write(key: 'pack_version', value: '$version');
  }

  static Future<void> wipePack() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
    await _s.delete(key: 'pack_version');
  }

  static Future<void> wipeAll() async {
    await wipePack();
    await _s.delete(key: 'license');
  }

  static Future<SecretKey> _packKey(List<int> master, int version) async {
    final mac = await Hmac.sha256().calculateMac(utf8.encode('ea-pack-v$version'), secretKey: SecretKey(master));
    return SecretKey(mac.bytes);
  }

  /// Decrypts and parses a pack. Throws if the key or file is wrong.
  static Future<Pack> decrypt(List<int> data, List<int> master, int version) async {
    final box = SecretBox(data.sublist(12, data.length - 16),
        nonce: data.sublist(0, 12), mac: Mac(data.sublist(data.length - 16)));
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: await _packKey(master, version));
    final json = utf8.decode(gzip.decode(clear));
    return Pack.fromJson(jsonDecode(json) as Map<String, dynamic>);
  }

  /// Opens the newest content available: a downloaded update if it is newer
  /// than the pack built into the app, otherwise the built-in pack.
  static Future<Pack?> open(List<int> master) async {
    final f = await _file();
    final have = await packVersion();
    if (await f.exists() && have > Env.bundledPackVersion) {
      try {
        return await decrypt(await f.readAsBytes(), master, have);
      } catch (_) {
        await wipePack();
      }
    }
    final data = await rootBundle.load('assets/pack.bin');
    return decrypt(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), master, Env.bundledPackVersion);
  }

  static Future<int> bestVersion() async {
    final have = await packVersion();
    return have > Env.bundledPackVersion && await hasPack() ? have : Env.bundledPackVersion;
  }
}

class Remote {
  /// Fetches settings. Returns the config and the server's clock (trusted time).
  static Future<(AppConfig, DateTime?)> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.parse('${Env.configUrl}?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}');
      final req = await client.getUrl(uri);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw HttpException('status ${res.statusCode}');
      final body = await res.transform(utf8.decoder).join();
      final cfg = AppConfig(jsonDecode(body) as Map<String, dynamic>);
      await Store.cacheConfig(body);
      DateTime? serverTime;
      final date = res.headers.value(HttpHeaders.dateHeader);
      if (date != null) {
        try {
          serverTime = HttpDate.parse(date);
        } catch (_) {}
      }
      return (cfg, serverTime);
    } finally {
      client.close(force: true);
    }
  }

  static Future<Uint8List> download(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(minutes: 3));
      if (res.statusCode != 200) throw HttpException('status ${res.statusCode}');
      final b = BytesBuilder(copy: false);
      await for (final c in res) {
        b.add(c);
      }
      return b.takeBytes();
    } finally {
      client.close(force: true);
    }
  }
}
