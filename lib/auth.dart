/// Connexion par e-mail et mot de passe (Firebase Authentication, API REST).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'texts.dart';

class AuthError implements Exception {
  final String message;
  AuthError(this.message);
  @override
  String toString() => message;
}

class AuthService extends ChangeNotifier {
  AuthService({required this.apiKey, this.file, http.Client? client}) : _http = client ?? http.Client();

  final String apiKey;
  final File? file;
  final http.Client _http;

  String? email;
  String? _idToken;
  String? _refreshToken;
  DateTime? _expiry;
  bool emailVerified = false;

  bool get signedIn => _refreshToken != null;

  Future<void> load() async {
    final f = file;
    if (f == null || !await f.exists()) return;
    try {
      final d = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      email = d['email'] as String?;
      _refreshToken = d['refreshToken'] as String?;
      emailVerified = d['emailVerified'] as bool? ?? false;
    } catch (_) {}
  }

  Future<void> _save() async {
    final f = file;
    if (f == null) return;
    await f.parent.create(recursive: true);
    await f.writeAsString(jsonEncode({'email': email, 'refreshToken': _refreshToken, 'emailVerified': emailVerified}));
  }

  Future<Map<String, dynamic>> _call(String url, Map<String, dynamic> body, {bool form = false}) async {
    http.Response r;
    try {
      r = form
          ? await _http.post(Uri.parse(url), body: body.map((k, v) => MapEntry(k, v.toString())))
              .timeout(const Duration(seconds: 30))
          : await _http
              .post(Uri.parse(url),
                  headers: {'Content-Type': 'application/json', 'X-Firebase-Locale': 'he'}, body: jsonEncode(body))
              .timeout(const Duration(seconds: 30));
    } on SocketException {
      throw AuthError(t('e_network'));
    } on http.ClientException {
      throw AuthError(t('e_network'));
    }
    final data = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode >= 200 && r.statusCode < 300) return data;
    final msg = ((data['error'] as Map?)?['message'] ?? '').toString();
    throw AuthError(_translate(msg));
  }

  static String _translate(String code) {
    if (code.startsWith('EMAIL_NOT_FOUND') || code.startsWith('INVALID_PASSWORD') ||
        code.startsWith('INVALID_LOGIN_CREDENTIALS') || code.startsWith('INVALID_EMAIL')) {
      return t('e_credentials');
    }
    if (code.startsWith('EMAIL_EXISTS')) return t('e_exists');
    if (code.startsWith('WEAK_PASSWORD')) return t('e_weak');
    if (code.startsWith('TOO_MANY_ATTEMPTS')) return t('e_many');
    return t('e_unknown') + code;
  }

  String _url(String method) => 'https://identitytoolkit.googleapis.com/v1/accounts:$method?key=$apiKey';

  void _takeTokens(Map<String, dynamic> d) {
    _idToken = (d['idToken'] ?? d['id_token']) as String?;
    _refreshToken = (d['refreshToken'] ?? d['refresh_token'] ?? _refreshToken) as String?;
    final exp = int.tryParse((d['expiresIn'] ?? d['expires_in'] ?? '3600').toString()) ?? 3600;
    _expiry = DateTime.now().add(Duration(seconds: exp - 120));
  }

  Future<void> signIn(String mail, String password) async {
    final d = await _call(_url('signInWithPassword'),
        {'email': mail.trim(), 'password': password, 'returnSecureToken': true});
    email = (d['email'] as String?) ?? mail.trim();
    _takeTokens(d);
    await _lookup();
    await _save();
    notifyListeners();
  }

  Future<void> signUp(String mail, String password) async {
    final d = await _call(_url('signUp'), {'email': mail.trim(), 'password': password, 'returnSecureToken': true});
    email = (d['email'] as String?) ?? mail.trim();
    _takeTokens(d);
    emailVerified = false;
    await sendVerification();
    await _save();
    notifyListeners();
  }

  Future<void> sendVerification() async {
    final tok = await idToken();
    await _call(_url('sendOobCode'), {'requestType': 'VERIFY_EMAIL', 'idToken': tok});
  }

  Future<void> sendPasswordReset(String mail) async {
    await _call(_url('sendOobCode'), {'requestType': 'PASSWORD_RESET', 'email': mail.trim()});
  }

  Future<void> _lookup() async {
    final d = await _call(_url('lookup'), {'idToken': _idToken});
    final users = d['users'] as List? ?? [];
    if (users.isNotEmpty) emailVerified = (users.first as Map)['emailVerified'] == true;
  }

  /// Après avoir cliqué sur le lien du courriel : nouveau jeton (avec la mention « vérifié »).
  Future<bool> recheckVerification() async {
    await _refresh();
    await _lookup();
    if (emailVerified) await _refresh();
    await _save();
    notifyListeners();
    return emailVerified;
  }

  Future<void> _refresh() async {
    if (_refreshToken == null) throw AuthError(t('e_credentials'));
    final d = await _call('https://securetoken.googleapis.com/v1/token?key=$apiKey',
        {'grant_type': 'refresh_token', 'refresh_token': _refreshToken}, form: true);
    _takeTokens(d);
  }

  /// Jeton valide pour Firestore (renouvelé automatiquement).
  Future<String> idToken({bool forceRefresh = false}) async {
    if (forceRefresh || _idToken == null || _expiry == null || DateTime.now().isAfter(_expiry!)) {
      await _refresh();
      await _save();
    }
    return _idToken!;
  }

  Future<void> signOut() async {
    email = null;
    _idToken = null;
    _refreshToken = null;
    _expiry = null;
    emailVerified = false;
    await _save();
    notifyListeners();
  }
}
