import 'dart:convert';
import 'dart:typed_data';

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
