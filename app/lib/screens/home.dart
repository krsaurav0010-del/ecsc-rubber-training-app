import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/license.dart';
import 'access_screens.dart';
import '../core/content.dart';
import '../core/theme.dart';

/// Read lessons and bookmarked questions, kept on this phone only.
class Marks {
  static const _s = FlutterSecureStorage();
  static Set<String> read = {}, saved = {};
  static Map<String, int> progress = {};
  static Future<void> load() async {
    try {
      progress = Map<String, int>.from(jsonDecode(await _s.read(key: 'prog') ?? '{}') as Map);
    } catch (_) {
      progress = {};
    }
    read = (await _s.read(key: 'read') ?? '').split(',').where((e) => e.isNotEmpty).toSet();
    await loadReader();
    saved = (await _s.read(key: 'saved') ?? '').split(',').where((e) => e.isNotEmpty).toSet();
  }

  static Future<void> markRead(String id) async {
    read.add(id);
    await _s.write(key: 'read', value: read.join(','));
  }

  static Future<void> setProgress(int module, int pct) async {
    if (progress['$module'] == pct) return;
    progress['$module'] = pct;
    await _s.write(key: 'prog', value: jsonEncode(progress));
  }

  // Module reader state: sections done, last section, section titles, text size.
  static Map<String, dynamic> reader = {};
  static Future<void> loadReader() async {
    try {
      reader = Map<String, dynamic>.from(jsonDecode(await _s.read(key: 'reader') ?? '{}') as Map);
    } catch (_) {
      reader = {};
    }
  }

  static Future<void> _saveReader() => _s.write(key: 'reader', value: jsonEncode(reader));
  static Map<String, dynamic> mod(int no) =>
      (reader['m$no'] ??= <String, dynamic>{'done': <int>[], 'at': 0, 'titles': <String>[]}) as Map<String, dynamic>;
  static Set<int> done(int no) => ((mod(no)['done'] as List?) ?? []).map((e) => (e as num).toInt()).toSet();
  static int at(int no) => (mod(no)['at'] as num?)?.toInt() ?? 0;
  static List<String> titles(int no) => List<String>.from((mod(no)['titles'] as List?) ?? const []);
  static double get scale => (reader['scale'] as num?)?.toDouble() ?? 1.0;

  static Future<void> setTitles(int no, List<String> t) async {
    mod(no)['titles'] = t;
    await _saveReader();
  }

  static Future<void> setAt(int no, int i) async {
    mod(no)['at'] = i;
    await _saveReader();
  }

  static Future<void> markDone(int no, int i, int total) async {
    final d = done(no)..add(i);
    mod(no)['done'] = d.toList()..sort();
    await _saveReader();
    if (total > 0) await setProgress(no, (d.length * 100 / total).round().clamp(0, 100));
  }

  static Future<void> setScale(double v) async {
    reader['scale'] = v;
    await _saveReader();
  }

  static Future<void> toggleSaved(String id) async {
    saved.contains(id) ? saved.remove(id) : saved.add(id);
    await _s.write(key: 'saved', value: saved.join(','));
  }
}

class HomeShell extends StatefulWidget {
  final Pack pack;
  final AppConfig config;
  final License license;
  final Future<void> Function(License) onNewCode;
  const HomeShell(
      {super.key, required this.pack, required this.config, required this.license, required this.onNewCode});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int tab = 0;
  bool ready = false;

  @override
  void initState() {
    super.initState();
    Marks.load().then((_) {
      if (mounted) setState(() => ready = true);
    });
  }

  String get _stamp {
    final n = widget.license.name.trim();
    return n.isEmpty ? widget.license.phoneId : '$n · ${widget.license.phoneId}';
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['Learn', 'Q&A Bank', 'Practice', 'My account'];
    final pages = [
      LearnTab(pack: widget.pack, stamp: _stamp, onChanged: () => setState(() {})),
      QATab(pack: widget.pack),
      PracticeTab(pack: widget.pack),
      MeTab(pack: widget.pack, config: widget.config, license: widget.license, onNewCode: widget.onNewCode),
    ];
    return Scaffold(
        appBar: AppBar(
          title: Text(titles[tab], style: const TextStyle(fontWeight: FontWeight.w700)),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: Text(widget.config.appName, style: const TextStyle(fontSize: 12, color: Color(0xFFCFE3DF))),
              ),
            ),
          ],
        ),
        body: ready ? IndexedStack(index: tab, children: pages) : const Center(child: CircularProgressIndicator()),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          backgroundColor: Colors.white,
          indicatorColor: C.tealSoft,
          onDestinationSelected: (i) => setState(() => tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Learn'),
            NavigationDestination(icon: Icon(Icons.forum_outlined), label: 'Q&A Bank'),
            NavigationDestination(icon: Icon(Icons.check_box_outlined), label: 'Practice'),
            NavigationDestination(icon: Icon(Icons.person_outline), label: 'Me'),
          ],
        ),
      );
  }
}

// ---------------------------------------------------------------- Learn

class LearnTab extends StatelessWidget {
  final Pack pack;
  final String stamp;
  final VoidCallback onChanged;
  const LearnTab({super.key, required this.pack, required this.stamp, required this.onChanged});

  double _progress(Module m) {
    if (m.html.isNotEmpty) return (Marks.progress['${m.no}'] ?? 0) / 100;
    return m.lessons.isEmpty ? 0 : m.lessons.where((l) => Marks.read.contains(l.id)).length / m.lessons.length;
  }

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: pack.modules.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final m = pack.modules[i];
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ModuleScreen(module: m, stamp: stamp, pack: pack)));
              onChanged();
            },
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: C.line)),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.tealSoft, borderRadius: BorderRadius.circular(10)),
                  child: Text('${m.no}', style: const TextStyle(fontWeight: FontWeight.w700, color: C.deep)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    if (m.level.isNotEmpty || m.hours.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text([m.level, m.hours].where((e) => e.isNotEmpty).join(' · '),
                          style: const TextStyle(fontSize: 12, color: C.muted)),
                    ],
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                          value: _progress(m), minHeight: 5, color: C.amber, backgroundColor: const Color(0xFFE3EAE8)),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class ModuleScreen extends StatefulWidget {
  final Module module;
  final String stamp;
  final Pack pack;
  const ModuleScreen({super.key, required this.module, required this.stamp, required this.pack});
  @override
  State<ModuleScreen> createState() => _ModuleScreenState();
}

class _ModuleScreenState extends State<ModuleScreen> {
  @override
  Widget build(BuildContext context) {
    final m = widget.module;
    final related = widget.pack.qa.where((q) => q.module == m.no).toList();
    final practice = widget.pack.mcq.where((q) => q.module == m.no).length;
    final pct = Marks.progress['${m.no}'] ?? 0;
    return Scaffold(
        appBar: AppBar(title: Text('Module ${m.no}')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(m.title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          if (m.summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(m.summary, style: const TextStyle(fontSize: 15, height: 1.5, color: C.muted)),
          ],
          if (m.level.isNotEmpty || m.hours.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              if (m.level.isNotEmpty) Chip(label: Text(m.level), backgroundColor: C.tealSoft),
              if (m.hours.isNotEmpty) Chip(label: Text(m.hours), backgroundColor: C.amberSoft),
            ]),
          ],
          const SizedBox(height: 16),
          if (m.html.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: card(color: C.deep),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(pct == 0 ? 'Not started' : '$pct% complete',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                      value: pct / 100, minHeight: 6, color: C.amber, backgroundColor: const Color(0x33FFFFFF)),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: C.amber, foregroundColor: C.ink),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(pct == 0 ? 'Start module' : 'Continue module'),
                  onPressed: () => _open(Marks.at(m.no)),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            ..._sections(m),
          ],
          for (var i = 0; i < m.lessons.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
                  title: Text('${i + 1} · ${m.lessons[i].title}', style: const TextStyle(fontSize: 15)),
                  trailing: Marks.read.contains(m.lessons[i].id)
                      ? const Icon(Icons.check_circle, color: C.teal)
                      : const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => LessonScreen(module: m, index: i, stamp: widget.stamp)));
                    setState(() {});
                  },
                ),
              ),
            ),
          if (m.lessons.isEmpty && m.html.isEmpty)
            const Text('Lessons for this module are coming soon.', style: TextStyle(color: C.muted)),
          if (related.isNotEmpty)
            _tile(Icons.forum_outlined, 'Exam-style questions', '${related.length} questions with answers', () {
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('Module ${m.no} questions')),
                          body: QAList(items: related),
                        )));
            }),
          if (practice > 0)
            _tile(Icons.check_box_outlined, 'Practice', '$practice multiple-choice questions', () {
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(
                          appBar: AppBar(title: Text('Module ${m.no} practice')),
                          body: PracticeTab(pack: widget.pack, startModule: m.no),
                        )));
            }),
        ]),
      );
  }

  Future<void> _open(int at) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ModulePage(module: widget.module, start: at)));
    if (mounted) setState(() {});
  }

  List<Widget> _sections(Module m) {
    final t = Marks.titles(m.no);
    if (t.isEmpty) return const [];
    final done = Marks.done(m.no);
    return [
      const Padding(
        padding: EdgeInsets.fromLTRB(2, 6, 0, 8),
        child: Text('Sections', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.deep)),
      ),
      Container(
        decoration: card(),
        child: Column(children: [
          for (var i = 0; i < t.length; i++)
            InkWell(
              onTap: () => _open(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                    border: i == 0 ? null : const Border(top: BorderSide(color: Color(0xFFEDF2F0)))),
                child: Row(children: [
                  SizedBox(
                    width: 26,
                    child: done.contains(i)
                        ? const Icon(Icons.check_circle, color: C.teal, size: 20)
                        : Text('$i', style: const TextStyle(color: C.muted, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(t[i], style: const TextStyle(fontSize: 15))),
                  const Icon(Icons.chevron_right, color: C.muted, size: 20),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _tile(IconData icon, String title, String sub, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
            leading: Icon(icon, color: C.teal),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(sub),
            trailing: const Icon(Icons.chevron_right),
            onTap: onTap,
          ),
        ),
      );
}

/// Reads a module one section at a time. The module page is loaded from
/// memory with a phone layout layer (assets/reader_layer.html); the app's own
/// bars move between sections. FLAG_SECURE blocks screenshots.
class ModulePage extends StatefulWidget {
  final Module module;
  final int start;
  const ModulePage({super.key, required this.module, this.start = 0});
  @override
  State<ModulePage> createState() => _ModulePageState();
}

class _ModulePageState extends State<ModulePage> {
  late final WebViewController ctl;
  bool loading = true;
  List<String> titles = [];
  int at = 0;
  double scale = Marks.scale;
  late final String base = 'https://module${widget.module.no}.academy.local/';
  static String? _layer;

  int get no => widget.module.no;

  @override
  void initState() {
    super.initState();
    titles = Marks.titles(no);
    at = widget.start;
    ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..enableZoom(false)
      ..addJavaScriptChannel('Academy', onMessageReceived: (msg) => _onMessage(msg.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) async {
          final go = at.clamp(0, titles.isEmpty ? 999 : titles.length - 1);
          await ctl.runJavaScript('window.academyScale&&academyScale($scale);window.academyGo&&academyGo($go);');
          if (mounted) setState(() => loading = false);
        },
        onNavigationRequest: (req) {
          final u = req.url;
          if (u.startsWith(base) || u.startsWith('about:') || u.startsWith('data:')) {
            return NavigationDecision.navigate;
          }
          if (u.startsWith('http://') || u.startsWith('https://')) {
            launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication);
          }
          return NavigationDecision.prevent;
        },
      ));
    _load();
  }

  Future<void> _load() async {
    _layer ??= await rootBundle.loadString('assets/reader_layer.html');
    var html = widget.module.html;
    final i = html.toLowerCase().lastIndexOf('</body>');
    html = i < 0 ? html + _layer! : html.substring(0, i) + _layer! + html.substring(i);
    await ctl.loadHtmlString(html, baseUrl: base);
  }

  void _onMessage(String raw) {
    Map<String, dynamic> m;
    try {
      final v = jsonDecode(raw);
      if (v is! Map) return;
      m = Map<String, dynamic>.from(v);
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'sections':
        final t = List<String>.from(m['titles'] as List);
        Marks.setTitles(no, t);
        if (mounted) setState(() => titles = t);
        break;
      case 'at':
        final i = (m['i'] as num).toInt();
        Marks.setAt(no, i);
        if (mounted) setState(() => at = i);
        break;
      case 'zoom':
        final h = m['html'] as String? ?? '';
        if (h.isNotEmpty) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ZoomPage(module: widget.module, inner: h)));
        }
        break;
    }
  }

  Future<void> _go(int i) async {
    if (i < 0 || i >= titles.length) return;
    await ctl.runJavaScript('academyGo($i)');
  }

  Future<void> _next() async {
    await Marks.markDone(no, at, titles.length);
    if (at >= titles.length - 1) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    await _go(at + 1);
  }

  Future<void> _scale(double d) async {
    scale = (scale + d).clamp(0.85, 1.4);
    await Marks.setScale(scale);
    await ctl.runJavaScript('academyScale($scale)');
  }

  void _contents() {
    final done = Marks.done(no);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (_, sc) => ListView(controller: sc, padding: const EdgeInsets.fromLTRB(8, 8, 8, 24), children: [
          Center(
            child: Container(
                width: 40, height: 4, decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(2))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
            child: Text('Contents · ${done.length} of ${titles.length} done',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.deep)),
          ),
          for (var i = 0; i < titles.length; i++)
            ListTile(
              selected: i == at,
              selectedTileColor: C.tealSoft,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              leading: done.contains(i)
                  ? const Icon(Icons.check_circle, color: C.teal)
                  : CircleAvatar(
                      radius: 12,
                      backgroundColor: i == at ? C.teal : C.ground,
                      child: Text('$i',
                          style: TextStyle(fontSize: 11, color: i == at ? Colors.white : C.muted))),
              title: Text(titles[i], style: TextStyle(fontWeight: i == at ? FontWeight.w700 : FontWeight.w400)),
              onTap: () {
                Navigator.of(ctx).pop();
                _go(i);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = titles.length;
    final last = n > 0 && at >= n - 1;
    final title = n > 0 && at < n ? titles[at] : widget.module.title;
    final doneCount = Marks.done(no).length;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.module.title,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(n == 0 ? 'Loading…' : 'Section $at of ${n - 1} · $title',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFFCFE3DF))),
        ]),
        actions: [
          IconButton(tooltip: 'Smaller text', icon: const Icon(Icons.text_decrease), onPressed: () => _scale(-0.1)),
          IconButton(tooltip: 'Larger text', icon: const Icon(Icons.text_increase), onPressed: () => _scale(0.1)),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(
            value: n == 0 ? 0 : doneCount / n,
            minHeight: 4,
            color: C.amber,
            backgroundColor: const Color(0x33FFFFFF),
          ),
        ),
      ),
      body: Stack(children: [
        WebViewWidget(controller: ctl),
        if (loading) const ColoredBox(color: Colors.white, child: Center(child: CircularProgressIndicator())),
      ]),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: C.line))),
          child: Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: at > 0 ? () => _go(at - 1) : null,
                icon: const Icon(Icons.chevron_left),
                label: const Text('Previous'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: n == 0 ? null : _contents,
                icon: const Icon(Icons.list),
                label: const Text('Contents'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                onPressed: n == 0 ? null : _next,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(last ? 'Finish' : 'Next'),
                  Icon(last ? Icons.check : Icons.chevron_right, size: 20),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Full-screen view of one diagram, chart or table, with pinch zoom.
/// Turn the phone sideways for more room.
class ZoomPage extends StatefulWidget {
  final Module module;
  final String inner;
  const ZoomPage({super.key, required this.module, required this.inner});
  @override
  State<ZoomPage> createState() => _ZoomPageState();
}

class _ZoomPageState extends State<ZoomPage> {
  late final WebViewController ctl;

  @override
  void initState() {
    super.initState();
    final styles = RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false)
        .allMatches(widget.module.html)
        .map((m) => m.group(0))
        .join();
    final page = '<!DOCTYPE html><html class="ea"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=6, user-scalable=yes">'
        '$styles<style>@media print{body{display:none}} body{margin:0;padding:12px;background:#fff!important}'
        'svg{width:100%!important;height:auto!important;max-width:none!important;min-width:0!important}img{width:100%;height:auto}'
        '.tablewrap{overflow:visible!important;border:0!important}table{font-size:14px}th,td{padding:8px 10px;border-bottom:1px solid #DCE6E3;vertical-align:top;text-align:left}'
        'th{background:#E3F0ED}.cap{color:#4A5D5C;font-size:14px}</style></head>'
        '<body>${widget.inner}</body></html>';
    ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setBackgroundColor(Colors.white)
      ..enableZoom(true)
      ..setNavigationDelegate(NavigationDelegate(
          onNavigationRequest: (r) => r.url.startsWith('about:') || r.url.startsWith('data:')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent))
      ..loadHtmlString(page, baseUrl: 'https://zoom.academy.local/');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(title: const Text('Pinch to zoom · turn sideways for more room', style: TextStyle(fontSize: 14))),
        body: WebViewWidget(controller: ctl),
      );
}

class LessonScreen extends StatefulWidget {
  final Module module;
  final int index;
  final String stamp;
  const LessonScreen({super.key, required this.module, required this.index, required this.stamp});
  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  late int i = widget.index;

  @override
  Widget build(BuildContext context) {
    final lessons = widget.module.lessons;
    final l = lessons[i];
    Marks.markRead(l.id);
    return Scaffold(
        appBar: AppBar(title: Text('Lesson ${i + 1} of ${lessons.length}')),
        body: ListView(padding: const EdgeInsets.fromLTRB(18, 18, 18, 32), children: [
          Text(l.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 14),
          ...RichBody.build(l.body, l.images),
          const SizedBox(height: 24),
          Row(children: [
            if (i > 0)
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => setState(() => i--),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      child: const Text('Previous'))),
            if (i > 0 && i < lessons.length - 1) const SizedBox(width: 12),
            if (i < lessons.length - 1)
              Expanded(child: FilledButton(onPressed: () => setState(() => i++), child: const Text('Next lesson'))),
          ]),
        ]),
      );
  }
}

/// Light formatting for lesson and answer text:
///   ## Heading   - bullet   (two spaces) - sub-bullet   1. numbered
///   **bold**     | table | rows |     [img:1] (first image of the lesson)
/// A blank line starts a new paragraph.
class RichBody {
  static const _base = TextStyle(fontSize: 16, height: 1.6, color: C.ink);

  static TextSpan _spans(String text, [TextStyle style = _base]) {
    final parts = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*');
    var last = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > last) parts.add(TextSpan(text: text.substring(last, m.start)));
      parts.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
      last = m.end;
    }
    if (last < text.length) parts.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: parts);
  }

  static Widget _text(String t) => Text.rich(_spans(t));

  static Widget _table(List<String> rows) {
    final cells = rows
        .where((r) => !RegExp(r'^\|?\s*:?-{2,}').hasMatch(r.trim()))
        .map((r) => r.trim().replaceAll(RegExp(r'^\||\|$'), '').split('|').map((c) => c.trim()).toList())
        .toList();
    if (cells.isEmpty) return const SizedBox();
    final cols = cells.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: C.line),
          children: [
            for (var r = 0; r < cells.length; r++)
              TableRow(
                decoration: BoxDecoration(color: r == 0 ? C.tealSoft : Colors.white),
                children: [
                  for (var c = 0; c < cols; c++)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text.rich(_spans(c < cells[r].length ? cells[r][c] : '',
                            TextStyle(fontSize: 14, height: 1.4, color: C.ink, fontWeight: r == 0 ? FontWeight.w700 : null))),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static List<Widget> build(String body, List images) {
    final out = <Widget>[];
    final para = StringBuffer();
    final table = <String>[];
    void flush() {
      if (para.isNotEmpty) {
        out.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: _text(para.toString().trim())));
        para.clear();
      }
      if (table.isNotEmpty) {
        out.add(_table(List.of(table)));
        table.clear();
      }
    }

    Widget bullet(String mark, String t, double indent) => Padding(
          padding: EdgeInsets.only(bottom: 6, left: indent),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: mark.length > 2 ? 30 : 18, child: Text(mark, style: _base.copyWith(color: C.teal))),
            Expanded(child: _text(t)),
          ]),
        );

    var inEq = false;
    final eq = <String>[];
    for (final raw in body.split('\n')) {
      final line = raw.trimRight();
      if (line.trimLeft().startsWith('```')) {
        if (inEq) {
          out.add(Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.ground, borderRadius: BorderRadius.circular(10)),
            child: Text(eq.join('\n'), textAlign: TextAlign.center, style: _base.copyWith(fontSize: 15)),
          ));
          eq.clear();
        } else {
          flush();
        }
        inEq = !inEq;
        continue;
      }
      if (inEq) {
        if (line.trim().isNotEmpty) eq.add(line.trim());
        continue;
      }
      final t = line.trimLeft();
      final indent = line.length - t.length >= 2 ? 22.0 : 4.0;
      final img = RegExp(r'^\[img:(\d+)\]$').firstMatch(t);
      final nm = RegExp(r'^(\d+)[.)]\s+(.*)$').firstMatch(t);
      if (t.startsWith('|')) {
        if (para.isNotEmpty) {
          final p = para.toString();
          para.clear();
          out.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: _text(p.trim())));
        }
        table.add(t);
        continue;
      }
      if (table.isNotEmpty) flush();
      if (t.isEmpty) {
        flush();
      } else if (t.startsWith('#')) {
        flush();
        out.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Text(t.replaceFirst(RegExp(r'^#+\s*'), ''),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.deep)),
        ));
      } else if (t.startsWith('- ') || t.startsWith('* ')) {
        flush();
        out.add(bullet(indent > 4 ? '◦' : '•', t.substring(2), indent));
      } else if (nm != null) {
        flush();
        out.add(bullet('${nm.group(1)}.', nm.group(2)!, indent));
      } else if (img != null) {
        flush();
        final n = int.parse(img.group(1)!) - 1;
        if (n >= 0 && n < images.length) {
          out.add(Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(images[n])),
          ));
        }
      } else {
        para.write('$t ');
      }
    }
    flush();
    return out;
  }
}

// ---------------------------------------------------------------- Q&A

class QATab extends StatefulWidget {
  final Pack pack;
  const QATab({super.key, required this.pack});
  @override
  State<QATab> createState() => _QATabState();
}

class _QATabState extends State<QATab> {
  String subject = 'All', query = '';
  bool onlySaved = false;

  @override
  Widget build(BuildContext context) {
    final subjects = ['All', ...widget.pack.subjects];
    final q = query.toLowerCase();
    final items = widget.pack.qa.where((x) {
      if (subject != 'All' && x.subject != subject) return false;
      if (onlySaved && !Marks.saved.contains(x.id)) return false;
      if (q.isNotEmpty && !x.q.toLowerCase().contains(q) && !x.a.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: TextField(
          decoration: InputDecoration(
              hintText: 'Search ${widget.pack.qa.length} questions', prefixIcon: const Icon(Icons.search)),
          onChanged: (v) => setState(() => query = v),
        ),
      ),
      SizedBox(
        height: 46,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final s in subjects)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(s),
                  selected: subject == s,
                  selectedColor: C.deep,
                  labelStyle: TextStyle(color: subject == s ? Colors.white : C.deep, fontWeight: FontWeight.w600),
                  onSelected: (_) => setState(() => subject = s),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FilterChip(
                label: const Text('Saved'),
                selected: onlySaved,
                onSelected: (v) => setState(() => onlySaved = v),
              ),
            ),
          ],
        ),
      ),
      Expanded(child: QAList(items: items, onChanged: () => setState(() {}))),
    ]);
  }
}

const _kindLabel = {'quick': 'QUICK RECALL', 'long': 'DESCRIPTIVE', 'reason': 'GIVE REASONS', 'worked': 'NUMERICAL'};

class QAList extends StatefulWidget {
  final List<QA> items;
  final VoidCallback? onChanged;
  const QAList({super.key, required this.items, this.onChanged});
  @override
  State<QAList> createState() => _QAListState();
}

class _QAListState extends State<QAList> {
  String? open;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) {
      return const Center(child: Text('No questions match.', style: TextStyle(color: C.muted)));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final x = items[i];
        final isOpen = open == x.id;
        return Container(
          decoration: card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            InkWell(
              onTap: () => setState(() => open = isOpen ? null : x.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${_kindLabel[x.kind] ?? x.kind.toUpperCase()} · ${x.subject}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: C.teal)),
                      const SizedBox(height: 4),
                      Text(x.q, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4)),
                    ]),
                  ),
                  IconButton(
                    tooltip: 'Save',
                    icon: Icon(Marks.saved.contains(x.id) ? Icons.bookmark : Icons.bookmark_border, color: C.teal),
                    onPressed: () async {
                      await Marks.toggleSaved(x.id);
                      setState(() {});
                      widget.onChanged?.call();
                    },
                  ),
                ]),
              ),
            ),
            if (isOpen)
              Container(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE3EAE8)))),
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: RichBody.build(x.a, const [])),
              ),
          ]),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- Practice

class PracticeTab extends StatefulWidget {
  final Pack pack;
  final int startModule;
  const PracticeTab({super.key, required this.pack, this.startModule = 0});
  @override
  State<PracticeTab> createState() => _PracticeTabState();
}

class _PracticeTabState extends State<PracticeTab> {
  late int module = widget.startModule; // 0 = all
  late List<MCQ> deck = _deck();
  int i = 0, picked = -1;

  List<MCQ> _deck() {
    final list = widget.pack.mcq.where((m) => module == 0 || m.module == module).toList()..shuffle();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final mods = widget.pack.modules.where((m) => widget.pack.mcq.any((q) => q.module == m.no)).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Optional practice. Nothing is scored or stored.', style: TextStyle(color: C.muted, fontSize: 14)),
      const SizedBox(height: 10),
      DropdownButtonFormField<int>(
        initialValue: module,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Topic'),
        items: [
          const DropdownMenuItem(value: 0, child: Text('All modules')),
          for (final m in mods) DropdownMenuItem(value: m.no, child: Text('${m.no} · ${m.title}')),
        ],
        onChanged: (v) => setState(() {
          module = v ?? 0;
          deck = _deck();
          i = 0;
          picked = -1;
        }),
      ),
      const SizedBox(height: 14),
      if (deck.isEmpty)
        const Text('No practice questions here yet.', style: TextStyle(color: C.muted))
      else
        _card(deck[i % deck.length]),
    ]);
  }

  Widget _card(MCQ q) {
    final answered = picked >= 0;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('QUESTION ${i % deck.length + 1} OF ${deck.length}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.teal)),
        const SizedBox(height: 8),
        Text(q.q, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, height: 1.45)),
        const SizedBox(height: 14),
        for (var k = 0; k < q.options.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: const Size.fromHeight(50),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                backgroundColor: answered && k == q.correct
                    ? C.tealSoft
                    : (answered && k == picked ? C.wrongSoft : Colors.white),
                side: BorderSide(
                    width: 2,
                    color: answered && k == q.correct ? C.teal : (answered && k == picked ? C.wrong : C.line)),
                foregroundColor: C.ink,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: answered ? null : () => setState(() => picked = k),
              child: Text(q.options[k], style: const TextStyle(fontSize: 15, color: C.ink)),
            ),
          ),
        if (answered) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: picked == q.correct ? C.tealSoft : C.wrongSoft, borderRadius: BorderRadius.circular(12)),
            child: Text('${picked == q.correct ? 'Correct.' : 'Not quite.'} ${q.why}',
                style: const TextStyle(fontSize: 14, height: 1.5)),
          ),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: () => setState(() {
                    i++;
                    picked = -1;
                  }),
              child: const Text('Next question')),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------- Me

class MeTab extends StatelessWidget {
  final Pack pack;
  final AppConfig config;
  final License license;
  final Future<void> Function(License) onNewCode;
  const MeTab({super.key, required this.pack, required this.config, required this.license, required this.onNewCode});

  @override
  Widget build(BuildContext context) {
    final exp = license.expiresAt;
    // expiresAt is the first day without access; show the last day with access.
    final last = exp?.subtract(const Duration(days: 1));
    final name = license.name.trim();
    final rows = <List<String>>[
      ['Access', last == null ? 'No expiry' : 'Until ${last.day}/${last.month}/${last.year}'],
      ['Phone ID', license.phoneId],
      ['Content version', 'v${pack.version}'],
      if (config.support.isNotEmpty) ['Help', config.support],
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: card(),
        child: Row(children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: C.teal,
            child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 20)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name.isEmpty ? 'Subscriber' : name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const Text('Unlocked on this phone', style: TextStyle(color: C.muted)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      for (final r in rows)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: card(),
          child: Row(children: [
            Expanded(child: Text(r[0], style: const TextStyle(color: C.muted, fontSize: 15))),
            Flexible(
                child: SelectableText(r[1],
                    textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15))),
          ]),
        ),
      FutureBuilder<PackageInfo>(
        future: PackageInfo.fromPlatform(),
        builder: (_, s) => Text(
          s.hasData ? 'App version ${s.data!.version} (${s.data!.buildNumber})' : '',
          style: const TextStyle(color: C.muted, fontSize: 13),
        ),
      ),
      const SizedBox(height: 14),
      const Text(
        'Changing phones? Install the app on the new phone and send us its Phone ID. '
        'You will get a code for the new phone, and the old one will be switched off.',
        style: TextStyle(fontSize: 13, height: 1.5, color: C.muted),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        icon: const Icon(Icons.autorenew),
        label: const Text('Renew or enter a new code'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (ctx) => ActivationScreen(
            config: config,
            phoneId: license.phoneId,
            asPage: true,
            onUnlocked: (lic) async {
              Navigator.of(ctx).pop();
              await onNewCode(lic);
            },
          ),
        )),
      ),
      if (config.whatsapp.isNotEmpty) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: const Icon(Icons.chat_outlined),
          label: const Text('Contact support on WhatsApp'),
          onPressed: () => openWhatsApp(config, 'Hello, I need help. My Phone ID is ${license.phoneId}.'),
        ),
      ],
    ]);
  }
}
