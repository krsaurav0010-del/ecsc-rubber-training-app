import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/license.dart';
import '../core/theme.dart';

class LoadingScreen extends StatelessWidget {
  final String? text;
  const LoadingScreen({super.key, this.text});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.deep,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(color: C.amber),
            if (text != null) ...[
              const SizedBox(height: 18),
              Text(text!, style: const TextStyle(color: Colors.white, fontSize: 16)),
            ],
          ]),
        ),
      );
}

class _Frame extends StatelessWidget {
  final List<Widget> children;
  final bool dark;
  const _Frame({required this.children, this.dark = false});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: dark ? C.deep : C.ground,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 32, 24, 32), children: children),
        ),
      );
}

Widget _logo() => Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(color: C.amber, borderRadius: BorderRadius.circular(16)),
      child: const Icon(Icons.blur_circular, color: C.deep, size: 32),
    );

Widget _support(AppConfig c) => c.support.isEmpty
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text('Help: ${c.support}', style: const TextStyle(color: C.muted, fontSize: 14)),
      );

class MessageScreen extends StatelessWidget {
  final IconData icon;
  final String title, text;
  final AppConfig config;
  final VoidCallback? onRetry;
  const MessageScreen(
      {super.key, required this.icon, required this.title, required this.text, required this.config, this.onRetry});
  @override
  Widget build(BuildContext context) => _Frame(children: [
        const SizedBox(height: 60),
        Icon(icon, size: 56, color: C.teal),
        const SizedBox(height: 18),
        Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(text, style: const TextStyle(fontSize: 16, height: 1.5, color: C.muted)),
        _support(config),
        if (onRetry != null) ...[
          const SizedBox(height: 24),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ]);
}

class UpdateScreen extends StatelessWidget {
  final AppConfig config;
  final bool force;
  final VoidCallback onSkip;
  const UpdateScreen({super.key, required this.config, required this.force, required this.onSkip});
  @override
  Widget build(BuildContext context) => _Frame(children: [
        const SizedBox(height: 60),
        const Icon(Icons.system_update, size: 56, color: C.teal),
        const SizedBox(height: 18),
        Text(force ? 'Update required' : 'Update available',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(
          force
              ? 'This version can no longer be used. Download the latest version to continue. Your unlock and progress are kept.'
              : 'A newer version of the app is ready. Your unlock and progress are kept.',
          style: const TextStyle(fontSize: 16, height: 1.5, color: C.muted),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: config.apkUrl.isEmpty
              ? null
              : () => launchUrl(Uri.parse(config.apkUrl), mode: LaunchMode.externalApplication),
          child: const Text('Download update'),
        ),
        if (!force) TextButton(onPressed: onSkip, child: const Text('Later')),
        _support(config),
      ]);
}

Future<void> openWhatsApp(AppConfig c, String text) async {
  final uri = c.whatsapp.isEmpty
      ? Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}')
      : Uri.parse('https://wa.me/${c.whatsapp}?text=${Uri.encodeComponent(text)}');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Pay, send your Phone ID, paste the unlock code. Also used for renewals.
class ActivationScreen extends StatefulWidget {
  final AppConfig config;
  final String phoneId;
  final String reason; // '', 'expired', 'invalid'
  final Future<void> Function(License) onUnlocked;
  final bool asPage;
  const ActivationScreen(
      {super.key,
      required this.config,
      required this.phoneId,
      required this.onUnlocked,
      this.reason = '',
      this.asPage = false});
  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final name = TextEditingController();
  final utr = TextEditingController();
  final code = TextEditingController();
  String error = '';
  bool busy = false;

  AppConfig get c => widget.config;

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => code.text = d!.text!.trim());
  }

  Future<void> _unlock() async {
    setState(() {
      busy = true;
      error = '';
    });
    final (lic, why) = await License.parse(code.text, widget.phoneId);
    if (lic == null) {
      return setState(() {
        busy = false;
        error = why;
      });
    }
    if (lic.expiredAt(DateTime.now())) {
      return setState(() {
        busy = false;
        error = 'This code has already expired. Please ask for a new one.';
      });
    }
    try {
      await widget.onUnlocked(lic);
    } catch (_) {
      setState(() => error = 'Could not finish setting up. Check your internet and try again.');
    }
    if (mounted) setState(() => busy = false);
  }

  void _send() {
    final msg = StringBuffer('Unlock request for ${c.appName}\n')
      ..writeln('Name: ${name.text.trim()}')
      ..writeln('Phone ID: ${widget.phoneId}')
      ..writeln('Payment UTR: ${utr.text.trim()}');
    if (widget.reason == 'expired') msg.writeln('(Renewal)');
    openWhatsApp(c, msg.toString());
  }

  Widget _step(String n, String title, List<Widget> body) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
                radius: 13,
                backgroundColor: C.teal,
                child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700))),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 12),
          ...body,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      if (!widget.asPage) ...[
        _logo(),
        const SizedBox(height: 18),
        Text(widget.reason == 'expired' ? 'Renew your access' : 'Unlock ${c.appName}',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
      ],
      Text(
        widget.reason == 'expired'
            ? 'Your access period has ended. Pay for a new period and you will get a new unlock code.'
            : 'Access works on this phone only. Pay once, send us your Phone ID, and we will send you an unlock code.',
        style: const TextStyle(fontSize: 15, height: 1.5, color: C.muted),
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: card(color: C.deep),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('YOUR PHONE ID', style: TextStyle(color: Color(0xFFCFE3DF), fontSize: 12, letterSpacing: 1)),
              const SizedBox(height: 4),
              SelectableText(widget.phoneId,
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 2)),
            ]),
          ),
          IconButton(
            tooltip: 'Copy',
            icon: const Icon(Icons.copy, color: C.amber),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.phoneId));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Phone ID copied')));
            },
          ),
        ]),
      ),
      const SizedBox(height: 14),
      _step('1', c.price.isEmpty ? 'Pay by UPI' : 'Pay ${c.price} by UPI', [
        if (c.plans.isNotEmpty) ...[
          Text(c.plans, style: const TextStyle(fontSize: 14, height: 1.5)),
          const SizedBox(height: 10),
        ],
        if (c.qrUrl.isNotEmpty)
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(c.qrUrl, width: 230, height: 230, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox(
                      height: 60, child: Center(child: Text('QR could not load. Use the UPI ID below.')))),
            ),
          ),
        if (c.upiId.isNotEmpty)
          Row(children: [
            Expanded(child: SelectableText('UPI ID: ${c.upiId}', style: const TextStyle(fontSize: 15))),
            IconButton(
              icon: const Icon(Icons.copy, size: 20),
              onPressed: () => Clipboard.setData(ClipboardData(text: c.upiId)),
            ),
          ]),
        if (c.qrUrl.isEmpty && c.upiId.isEmpty)
          const Text('Payment details will appear here. Please connect to the internet.',
              style: TextStyle(color: C.muted)),
        if (c.notice.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(c.notice, style: const TextStyle(fontSize: 14, height: 1.5, color: C.muted)),
        ],
      ]),
      _step('2', 'Send your details', [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Your name')),
        const SizedBox(height: 10),
        TextField(
            controller: utr,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '12-digit UTR / transaction number')),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.send),
          label: const Text('Send on WhatsApp'),
          onPressed: _send,
        ),
      ]),
      _step('3', 'Paste your unlock code', [
        TextField(
          controller: code,
          minLines: 2,
          maxLines: 4,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            labelText: 'Unlock code (starts with EA1.)',
            suffixIcon: IconButton(icon: const Icon(Icons.content_paste), onPressed: _paste),
          ),
        ),
        if (error.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(error, style: const TextStyle(color: C.wrong, fontSize: 14)),
        ],
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: C.amber, foregroundColor: C.ink),
          onPressed: busy ? null : _unlock,
          child: busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Unlock'),
        ),
      ]),
      _support(c),
    ];
    if (widget.asPage) {
      return Scaffold(
        appBar: AppBar(title: const Text('Renew or change code')),
        body: ListView(padding: const EdgeInsets.all(16), children: children),
      );
    }
    return _Frame(children: children);
  }
}
