import 'package:flutter/material.dart';

import '../auth.dart';
import '../config.dart';
import '../texts.dart';
import 'theme.dart';
import 'widgets.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.auth});
  final AuthService auth;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _hide = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  // Liste vide (fabrication sans ALLOWED_EMAILS) : toutes les adresses sont acceptées.
  bool _allowed(String mail) => allowedEmails.isEmpty || allowedEmails.contains(mail.trim().toLowerCase());

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '${t('e_unknown')}$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => _run(() => widget.auth.signIn(_email.text, _password.text));

  Future<void> _signUp() async {
    if (!_allowed(_email.text)) {
      setState(() => _error = t('l_not_allowed'));
      return;
    }
    await _run(() => widget.auth.signUp(_email.text, _password.text));
  }

  Future<void> _forgot() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = t('l_email'));
      return;
    }
    await _run(() async {
      await widget.auth.sendPasswordReset(_email.text);
      if (mounted) toast(context, t('l_reset_sent'));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const HText(appName)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(20),
            children: [
              Image.asset('assets/icon.png', height: 88),
              const SizedBox(height: 16),
              HText(t('l_title'), style: Theme.of(context).textTheme.headlineSmall),
              Note(t('l_intro')),
              const SizedBox(height: 8),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                autocorrect: false,
                decoration: InputDecoration(labelText: t('l_email'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _hide,
                textDirection: TextDirection.ltr,
                onSubmitted: (_) => _signIn(),
                decoration: InputDecoration(
                  labelText: t('l_password'),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                      icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _hide = !_hide)),
                ),
              ),
              if (_error != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: HText(_error!, style: TextStyle(color: pal(context).red))),
              const SizedBox(height: 16),
              if (_busy)
                const Center(child: CircularProgressIndicator())
              else ...[
                FilledButton(onPressed: _signIn, child: HText(t('l_signin'))),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: _signUp, child: HText(t('l_signup'))),
                TextButton(onPressed: _forgot, child: HText(t('l_forgot'))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class VerifyPage extends StatefulWidget {
  const VerifyPage({super.key, required this.auth});
  final AuthService auth;

  @override
  State<VerifyPage> createState() => _VerifyPageState();
}

class _VerifyPageState extends State<VerifyPage> {
  bool _busy = false;
  String? _msg;

  Future<void> _check() async {
    setState(() => _busy = true);
    try {
      final ok = await widget.auth.recheckVerification();
      if (!ok) setState(() => _msg = t('l_still_not'));
    } on AuthError catch (e) {
      setState(() => _msg = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    try {
      await widget.auth.sendVerification();
      setState(() => _msg = t('l_sent'));
    } on AuthError catch (e) {
      setState(() => _msg = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: HText(t('l_verify_title'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          HText(t('l_verify_text', {'e': widget.auth.email ?? ''})),
          if (_msg != null) Padding(padding: const EdgeInsets.only(top: 12), child: HText(_msg!)),
          const SizedBox(height: 20),
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else ...[
            FilledButton(onPressed: _check, child: HText(t('l_verified'))),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _resend, child: HText(t('l_resend'))),
            TextButton(onPressed: widget.auth.signOut, child: HText(t('m_logout'))),
          ],
        ],
      ),
    );
  }
}
