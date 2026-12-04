import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

import 'content.dart';
import 'device.dart';
import 'env.dart';

class AppConfig {
  final Map<String, dynamic> d;
  AppConfig(this.d);
  String get appName => (d['appName'] as String?)?.trim().isNotEmpty == true ? d['appName'] : 'Elastomer Academy';
  String get price => '${d['price'] ?? ''}';
  String get upiId => d['upiId'] ?? '';
  String get qrUrl => d['qrUrl'] ?? '';
  String get support => d['support'] ?? '';
  String get notice => d['notice'] ?? '';
  int get validityMonths => (d['validityMonths'] as num?)?.toInt() ?? 12;
  int get latestBuild => (d['latestBuild'] as num?)?.toInt() ?? 0;
  int get minBuild => (d['minBuild'] as num?)?.toInt() ?? 0;
  String get apkUrl => d['apkUrl'] ?? '';
  int get contentVersion => (d['contentVersion'] as num?)?.toInt() ?? 0;
  int get offlineDays => (d['offlineDays'] as num?)?.toInt() ?? 7;
  List<String> get allowedCerts => List<String>.from(d['allowedCertSha256'] ?? const []);
}

class UserDoc {
  final Map<String, dynamic> d;
  UserDoc(this.d);
  String get status => d['status'] ?? 'new';
  String get name => d['name'] ?? '';
  String get phone => d['phone'] ?? '';
  String get utr => d['utr'] ?? '';
  String get deviceModel => d['deviceModel'] ?? '';
  DateTime? get expiresAt => (d['expiresAt'] as Timestamp?)?.toDate();
  bool get moveRequested => d['moveRequest'] != null;
  bool get expired => expiresAt != null && expiresAt!.isBefore(DateTime.now());
}

/// Thrown when the server no longer accepts this phone (moved or revoked).
class DeviceRevoked implements Exception {}

class Backend {
  static final auth = FirebaseAuth.instance;
  static final db = FirebaseFirestore.instance;
  static FirebaseFunctions get fn => FirebaseFunctions.instanceFor(region: Env.region);

  static Future<AppConfig> config() async {
    final s = await db.doc('config/app').get();
    return AppConfig(s.data() ?? {});
  }

  static Stream<AppConfig> configStream() =>
      db.doc('config/app').snapshots().map((s) => AppConfig(s.data() ?? {}));

  static DocumentReference<Map<String, dynamic>> userRef() => db.doc('users/${auth.currentUser!.uid}');

  static Stream<UserDoc> userStream() => userRef().snapshots().map((s) => UserDoc(s.data() ?? {}));

  static Future<void> ensureUserDoc() async {
    final ref = userRef();
    final snap = await ref.get();
    if (!snap.exists) {
      await ref.set({
        'phone': auth.currentUser!.phoneNumber ?? '',
        'status': 'new',
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Registers this phone's hardware key. result is 'ok' or 'locked'
  /// (account already bound to a different phone, named in boundModel).
  static Future<Map<String, dynamic>> registerDevice() async {
    final r = await fn.httpsCallable('registerDevice').call({
      'deviceId': await Device.id(),
      'publicKey': await Device.publicKey(),
      'model': await Device.model(),
    });
    return Map<String, dynamic>.from(r.data as Map);
  }

  static Future<void> requestMove() async {
    await fn.httpsCallable('requestMove').call({
      'deviceId': await Device.id(),
      'publicKey': await Device.publicKey(),
      'model': await Device.model(),
    });
  }

  static Future<void> submitPayment(String name, String utr) async {
    await userRef().update({
      'name': name.trim(),
      'utr': utr.trim(),
      'status': 'pending',
      'submittedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Challenge-response with the hardware key, then downloads the encrypted
  /// pack if a newer version is live. Throws on failure.
  static Future<void> syncContent(int liveVersion) async {
    final nonceRes = await fn.httpsCallable('getNonce').call();
    final nonce = (nonceRes.data as Map)['nonce'] as String;
    final sig = await Device.sign(nonce);
    final HttpsCallableResult<dynamic> res;
    try {
      res = await fn.httpsCallable('getAccess').call({'deviceId': await Device.id(), 'signature': sig});
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied') {
        await PackStore.wipe();
        throw DeviceRevoked();
      }
      rethrow;
    }
    final m = Map<String, dynamic>.from(res.data as Map);
    final version = (m['version'] as num).toInt();
    final local = await PackStore.localVersion();
    if (version != local || await PackStore.open() == null) {
      final ref = FirebaseStorage.instance.ref(m['path'] as String);
      final bytes = await ref.getData(60 * 1024 * 1024);
      if (bytes == null) throw Exception('Content download failed');
      await PackStore.save(bytes, m['key'] as String, version);
    }
    await PackStore.markOnlineOk();
  }

  static Future<void> signOut() async {
    await PackStore.wipe();
    await auth.signOut();
  }
}
