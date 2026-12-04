import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/backend.dart';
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

Widget _signOut(BuildContext context) => TextButton(
      onPressed: () => Backend.signOut(),
      child: const Text('Sign out'),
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
              ? 'This version can no longer be used. Download the latest version to continue. Your account and progress are kept.'
              : 'A newer version of the app is ready. Your account and progress are kept.',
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

class LoginScreen extends StatefulWidget {
  final AppConfig config;
  const LoginScreen({super.key, required this.config});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController();
  final otp = TextEditingController();
  String? verificationId;
  String error = '';
  bool busy = false;

  Future<void> _send() async {
    final digits = phone.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 10) return setState(() => error = 'Enter your 10-digit mobile number.');
    setState(() {
      busy = true;
      error = '';
    });
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: '+91$digits',
      timeout: const Duration(seconds: 60),
      verificationCompleted: (cred) async {
        await FirebaseAuth.instance.signInWithCredential(cred);
      },
      verificationFailed: (e) => setState(() {
        busy = false;
        error = e.message ?? 'Could not send OTP. Try again.';
      }),
      codeSent: (id, _) => setState(() {
        verificationId = id;
        busy = false;
      }),
      codeAutoRetrievalTimeout: (id) => verificationId = id,
    );
  }

  Future<void> _verify() async {
    if (verificationId == null) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await FirebaseAuth.instance.signInWithCredential(
          PhoneAuthProvider.credential(verificationId: verificationId!, smsCode: otp.text.trim()));
    } on FirebaseAuthException catch (e) {
      setState(() {
        busy = false;
        error = e.code == 'invalid-verification-code' ? 'Wrong OTP. Please check and try again.' : (e.message ?? 'Sign-in failed.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(color: Color(0xFFCFE3DF), fontSize: 14, fontWeight: FontWeight.w600);
    InputDecoration dec(String h) => InputDecoration(
          hintText: h,
          fillColor: const Color(0xFF1B5354),
          hintStyle: const TextStyle(color: Color(0xFF8FB3AD)),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        );
    return _Frame(dark: true, children: [
      const SizedBox(height: 24),
      _logo(),
      const SizedBox(height: 20),
      Text(widget.config.appName,
          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      const Text('Rubber technology from polymer basics to finished products.',
          style: TextStyle(color: Color(0xFFCFE3DF), fontSize: 16, height: 1.5)),
      const SizedBox(height: 40),
      const Text('Mobile number', style: label),
      const SizedBox(height: 8),
      TextField(
        controller: phone,
        keyboardType: TextInputType.phone,
        style: const TextStyle(color: Colors.white, fontSize: 17),
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
        decoration: dec('10-digit number').copyWith(
            prefixText: '+91  ', prefixStyle: const TextStyle(color: Colors.white, fontSize: 17)),
      ),
      if (verificationId != null) ...[
        const SizedBox(height: 16),
        const Text('OTP', style: label),
        const SizedBox(height: 8),
        TextField(
          controller: otp,
          keyboardType: TextInputType.number,
          style: const TextStyle(color: Colors.white, fontSize: 17, letterSpacing: 4),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          decoration: dec('6-digit OTP'),
        ),
      ],
      const SizedBox(height: 20),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: C.amber, foregroundColor: C.deep),
        onPressed: busy ? null : (verificationId == null ? _send : _verify),
        child: Text(busy ? 'Please wait…' : (verificationId == null ? 'Send OTP' : 'Verify & continue')),
      ),
      if (error.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(error, style: const TextStyle(color: Color(0xFFFFC4A8), fontSize: 14)),
      ],
      const SizedBox(height: 16),
      const Text('One account per mobile number. Your subscription works on one phone only.',
          textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFA9C9C3), fontSize: 13, height: 1.5)),
    ]);
  }
}

class LockedScreen extends StatefulWidget {
  final String boundModel;
  final AppConfig config;
  const LockedScreen({super.key, required this.boundModel, required this.config});
  @override
  State<LockedScreen> createState() => _LockedScreenState();
}

class _LockedScreenState extends State<LockedScreen> {
  bool sent = false, busy = false;
  @override
  Widget build(BuildContext context) => _Frame(children: [
        const SizedBox(height: 60),
        const Icon(Icons.phonelink_lock, size: 56, color: C.teal),
        const SizedBox(height: 18),
        const Text('Active on another phone', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(
          'This account is registered to ${widget.boundModel.isEmpty ? 'another phone' : widget.boundModel}. '
          'A subscription works on one phone only. If you have changed your phone, request a move. '
          'The old phone stops working once it is approved.',
          style: const TextStyle(fontSize: 16, height: 1.5, color: C.muted),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: sent || busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    await Backend.requestMove();
                    setState(() => sent = true);
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: Text(sent ? 'Request sent – we will contact you' : 'Request move to this phone'),
        ),
        _signOut(context),
        _support(widget.config),
      ]);
}

class PaymentScreen extends StatefulWidget {
  final AppConfig config;
  final UserDoc user;
  final String reason;
  const PaymentScreen({super.key, required this.config, required this.user, required this.reason});
  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  late final name = TextEditingController(text: widget.user.name);
  final utr = TextEditingController();
  String error = '';
  bool busy = false;

  Future<void> _submit() async {
    final u = utr.text.trim();
    if (name.text.trim().length < 2) return setState(() => error = 'Enter your name.');
    if (!RegExp(r'^\d{12}$').hasMatch(u)) return setState(() => error = 'The UTR is the 12-digit number in your UPI app.');
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await Backend.submitPayment(name.text, u);
    } catch (_) {
      setState(() {
        busy = false;
        error = 'Could not submit. Check your internet and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.config;
    final validity = c.validityMonths == 0 ? 'Lifetime access on this phone' : '${c.validityMonths} months access';
    return _Frame(children: [
      Text(widget.reason == 'expired' ? 'Renew your subscription' : 'Activate your subscription',
          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
      if (widget.reason == 'rejected') ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: card(color: C.wrongSoft),
          child: const Text('We could not match your last payment. Please check the UTR and submit again, or contact support.',
              style: TextStyle(fontSize: 14, height: 1.5)),
        ),
      ],
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: card(),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(validity.toUpperCase(),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.muted)),
              const SizedBox(height: 4),
              const Text('All modules, Q&A bank and practice', style: TextStyle(fontSize: 15)),
            ]),
          ),
          Text('₹${c.price}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: C.deep)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: card(),
        child: Column(children: [
          if (c.qrUrl.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(c.qrUrl, width: 220, height: 220, fit: BoxFit.contain),
            ),
          if (c.upiId.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('UPI ID: ${c.upiId}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ],
          if (c.notice.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(c.notice, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: C.muted)),
          ],
        ]),
      ),
      const SizedBox(height: 18),
      const Text('Your name', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      TextField(controller: name, textCapitalization: TextCapitalization.words),
      const SizedBox(height: 14),
      const Text('UPI transaction ID (UTR, 12 digits)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      TextField(
        controller: utr,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
        decoration: const InputDecoration(hintText: 'e.g. 412345678901'),
      ),
      if (error.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(error, style: const TextStyle(color: C.wrong, fontSize: 14)),
      ],
      const SizedBox(height: 18),
      FilledButton(onPressed: busy ? null : _submit, child: Text(busy ? 'Submitting…' : 'Submit for activation')),
      const SizedBox(height: 10),
      const Text('After you submit, we match your UTR with our bank statement and unlock the app on this phone.',
          style: TextStyle(fontSize: 13, height: 1.5, color: C.muted)),
      _support(c),
      _signOut(context),
    ]);
  }
}

class PendingScreen extends StatelessWidget {
  final AppConfig config;
  final UserDoc user;
  const PendingScreen({super.key, required this.config, required this.user});
  @override
  Widget build(BuildContext context) => _Frame(children: [
        const SizedBox(height: 60),
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(color: C.amberSoft, shape: BoxShape.circle),
            child: const Icon(Icons.schedule, size: 40, color: Color(0xFFB66A00)),
          ),
        ),
        const SizedBox(height: 18),
        const Text('Payment under review',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(
          'UTR ${user.utr} received. This screen opens the app by itself as soon as your payment is confirmed.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, height: 1.5, color: C.muted),
        ),
        if (config.notice.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(config.notice, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: C.muted)),
        ],
        Center(child: _support(config)),
        const SizedBox(height: 24),
        _signOut(context),
      ]);
}
