import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class Lesson {
  final String id, title, body;
  final List<Uint8List> images;
  Lesson(this.id, this.title, this.body, this.images);
}

class Module {
  final int no;
  final String title, summary, level, hours;
  final List<Lesson> lessons;

  /// Full interactive page for the module (diagrams, labs, self-check).
  /// Empty when the module is written as plain lessons in the admin panel.
  final String html;
  Module(this.no, this.title, this.summary, this.lessons, {this.html = '', this.level = '', this.hours = ''});
}

class QA {
  final String id, subject, kind, q, a;
  final int module;
  QA(this.id, this.module, this.subject, this.kind, this.q, this.a);
}

class MCQ {
  final String id, q, why;
  final int module, correct;
  final List<String> options;
  MCQ(this.id, this.module, this.q, this.options, this.correct, this.why);
}

class Pack {
  final int version;
  final List<Module> modules;
  final List<QA> qa;
  final List<MCQ> mcq;
  Pack(this.version, this.modules, this.qa, this.mcq);

  List<String> get subjects {
    final s = <String>{};
    for (final x in qa) {
      if (x.subject.isNotEmpty) s.add(x.subject);
    }
    return s.toList()..sort();
  }

  static Pack fromJson(Map<String, dynamic> j) {
    List<Uint8List> imgs(dynamic list) =>
        ((list as List?) ?? []).map((e) => base64Decode(e as String)).toList();
    final modules = ((j['modules'] as List?) ?? [])
        .map((m) => Module(
              (m['no'] as num).toInt(),
              m['title'] as String? ?? '',
              m['summary'] as String? ?? '',
              ((m['lessons'] as List?) ?? [])
                  .map((l) => Lesson(l['id'] ?? '', l['title'] ?? '', l['body'] ?? '', imgs(l['images'])))
                  .toList(),
              html: m['html'] as String? ?? '',
              level: m['level'] as String? ?? '',
              hours: m['hours'] as String? ?? '',
            ))
        .toList()
      ..sort((a, b) => a.no.compareTo(b.no));
    final qa = ((j['qa'] as List?) ?? [])
        .map((x) => QA(x['id'] ?? '', (x['module'] as num?)?.toInt() ?? 0, x['subject'] ?? '', x['kind'] ?? '',
            x['q'] ?? '', x['a'] ?? ''))
        .toList();
    final mcq = ((j['mcq'] as List?) ?? [])
        .map((x) => MCQ(x['id'] ?? '', (x['module'] as num?)?.toInt() ?? 0, x['q'] ?? '',
            List<String>.from(x['options'] ?? x['o'] ?? const []),
            ((x['correct'] ?? x['a']) as num?)?.toInt() ?? 0,
            x['why'] ?? x['e'] ?? ''))
        .toList();
    return Pack((j['v'] as num?)?.toInt() ?? 0, modules, qa, mcq);
  }
}

/// Stores the downloaded pack exactly as served (AES-256-GCM encrypted).
/// The key is kept only in flutter_secure_storage, which is protected by
/// the Android Keystore, so copying the app's files to another phone is useless.
class PackStore {
  static const _secure = FlutterSecureStorage();
  static const _kKey = 'pack_key';
  static const _kVer = 'pack_version';
  static const _kLastOk = 'last_online_ok';

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/content.bin');
  }

  static Future<int> localVersion() async => int.tryParse(await _secure.read(key: _kVer) ?? '') ?? 0;

  static Future<void> save(Uint8List encrypted, String keyB64, int version) async {
    final f = await _file();
    await f.writeAsBytes(encrypted, flush: true);
    await _secure.write(key: _kKey, value: keyB64);
    await _secure.write(key: _kVer, value: '$version');
  }

  static Future<void> markOnlineOk() async =>
      _secure.write(key: _kLastOk, value: DateTime.now().millisecondsSinceEpoch.toString());

  static Future<DateTime?> lastOnlineOk() async {
    final v = int.tryParse(await _secure.read(key: _kLastOk) ?? '');
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  static Future<void> wipe() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
    await _secure.deleteAll();
  }

  /// File layout written by the server: 12-byte nonce | ciphertext | 16-byte tag.
  static Future<Pack?> open() async {
    final f = await _file();
    final keyB64 = await _secure.read(key: _kKey);
    if (!await f.exists() || keyB64 == null) return null;
    final bytes = await f.readAsBytes();
    if (bytes.length < 28) return null;
    final algo = AesGcm.with256bits();
    final box = SecretBox(
      bytes.sublist(12, bytes.length - 16),
      nonce: bytes.sublist(0, 12),
      mac: Mac(bytes.sublist(bytes.length - 16)),
    );
    final clear = await algo.decrypt(box, secretKey: SecretKey(base64Decode(keyB64)));
    return Pack.fromJson(jsonDecode(utf8.decode(clear)) as Map<String, dynamic>);
  }
}
