import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../core/config/supabase_config.dart';

/// Thrown when /api/auth/* rejects a request.
class BackendAuthException implements Exception {
  final int statusCode;
  final String message;
  BackendAuthException(this.statusCode, this.message);

  bool get isInvalidCredentials => statusCode == 401;

  @override
  String toString() => 'BackendAuthException($statusCode): $message';
}

/// The signed-in user as returned by the new NestJS backend.
class BackendUser {
  final Map<String, dynamic> raw;
  BackendUser(this.raw);

  String get id => (raw['id'] ?? '').toString();
  String? get email => raw['email']?.toString();
  String? get role => raw['role']?.toString();
}

/// Session handling for the new NestJS backend (`/api/auth/*`).
///
/// Access tokens last 1 hour; refresh tokens are single-use and rotate on
/// every refresh, so concurrent refreshes MUST be coalesced - a second call
/// would present an already-consumed token and sign the user out.
class BackendSession {
  static final BackendSession instance = BackendSession._();
  BackendSession._();

  static const _kAccess = 'mc_access_token';
  static const _kRefresh = 'mc_refresh_token';
  static const _kExpires = 'mc_access_expires_at';
  static const _kUser = 'mc_user';

  final _storage = const FlutterSecureStorage();
  final String _base = '${SupabaseConfig.url}/api/auth';

  String? _access;
  String? _refresh;
  int _expiresAt = 0; // epoch seconds
  BackendUser? _user;
  bool _loaded = false;
  Future<String?>? _refreshInFlight;

  final _changes = StreamController<BackendUser?>.broadcast();

  /// Emits the user on sign-in and null on sign-out.
  Stream<BackendUser?> get authChanges => _changes.stream;

  BackendUser? get currentUser => _user;
  bool get isSignedIn => _refresh != null;

  Future<void> load() async {
    if (_loaded) return;
    _access = await _storage.read(key: _kAccess);
    _refresh = await _storage.read(key: _kRefresh);
    _expiresAt = int.tryParse(await _storage.read(key: _kExpires) ?? '') ?? 0;
    final u = await _storage.read(key: _kUser);
    if (u != null) {
      try {
        _user = BackendUser(Map<String, dynamic>.from(jsonDecode(u) as Map));
      } catch (_) {}
    }
    _loaded = true;
  }

  Map<String, String> get _json => {'Content-Type': 'application/json'};

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body,
      {String? token}) async {
    final res = await http.post(
      Uri.parse('$_base$path'),
      headers: {..._json, if (token != null) 'Authorization': 'Bearer $token'},
      body: jsonEncode(body),
    );
    return _unwrap(res);
  }

  Map<String, dynamic> _unwrap(http.Response res) {
    Map<String, dynamic> body = {};
    try {
      final d = jsonDecode(res.body);
      if (d is Map) body = Map<String, dynamic>.from(d);
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    final m = body['message'];
    throw BackendAuthException(
      res.statusCode,
      m is List ? m.join(', ') : (m ?? 'Request failed (${res.statusCode})').toString(),
    );
  }

  Future<void> _store(Map<String, dynamic> r) async {
    _access = r['access_token'] as String;
    _refresh = r['refresh_token'] as String;
    final ttl = (r['expires_in'] as num?)?.toInt() ?? 3600;
    _expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + ttl;
    final u = r['user'];
    if (u is Map) _user = BackendUser(Map<String, dynamic>.from(u));
    await _storage.write(key: _kAccess, value: _access);
    await _storage.write(key: _kRefresh, value: _refresh);
    await _storage.write(key: _kExpires, value: '$_expiresAt');
    if (_user != null) {
      await _storage.write(key: _kUser, value: jsonEncode(_user!.raw));
    }
  }

  Future<void> _clear({bool notify = true}) async {
    _access = _refresh = null;
    _expiresAt = 0;
    _user = null;
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
    await _storage.delete(key: _kExpires);
    await _storage.delete(key: _kUser);
    if (notify) _changes.add(null);
  }

  /// Signs in against profiles, workers and internal staff (the backend
  /// decides which account the credentials belong to).
  Future<BackendUser> login(String email, String password) async {
    await load();
    final r = await _post('/login', {'email': email.trim(), 'password': password});
    await _store(r);
    _changes.add(_user);
    return _user!;
  }

  /// Returns a valid access token, refreshing if it expires within 60s.
  /// Returns null when signed out. Throws only if [forceRefresh] fails.
  Future<String?> accessToken({bool forceRefresh = false}) async {
    await load();
    if (_refresh == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final stale = _access == null || _expiresAt <= now + 60;
    if (!forceRefresh && !stale) return _access;
    try {
      return await _refreshOnce();
    } catch (_) {
      // A transient failure must not discard a token that is still valid.
      if (!forceRefresh && _access != null && _expiresAt > now) return _access;
      rethrow;
    }
  }

  Future<String?> _refreshOnce() {
    final active = _refreshInFlight;
    if (active != null) return active;
    final f = _doRefresh();
    _refreshInFlight = f;
    return f.whenComplete(() => _refreshInFlight = null);
  }

  Future<String?> _doRefresh() async {
    final token = _refresh;
    if (token == null) return null;
    try {
      final r = await _post('/refresh', {'refresh_token': token});
      await _store(r);
      return _access;
    } on BackendAuthException catch (e) {
      // 401 means the refresh token is spent/expired: the session is over.
      // Anything else (5xx, offline) is transient - keep the session.
      if (e.statusCode == 401) await _clear();
      rethrow;
    }
  }

  Future<BackendUser> me() async {
    final t = await accessToken();
    if (t == null) throw BackendAuthException(401, 'Not signed in');
    final res = await http.get(Uri.parse('$_base/me'),
        headers: {'Authorization': 'Bearer $t'});
    final u = _unwrap(res);
    _user = BackendUser(u);
    await _storage.write(key: _kUser, value: jsonEncode(u));
    return _user!;
  }

  Future<void> logout() async {
    await load();
    final t = _access;
    final r = _refresh;
    // Clear locally first so a network failure can never leave the user stuck.
    await _clear();
    if (t != null) {
      try {
        await _post('/logout', {if (r != null) 'refresh_token': r}, token: t);
      } catch (_) {}
    }
  }

  Future<void> requestPasswordReset(String email) async {
    await _post('/password-reset/request', {'email': email.trim()});
  }

  Future<void> confirmPasswordReset(String token, String newPassword) async {
    await _post('/password-reset/confirm',
        {'token': token, 'new_password': newPassword});
  }

  Future<void> changePassword(String current, String next) async {
    final t = await accessToken();
    if (t == null) throw BackendAuthException(401, 'Not signed in');
    await _post('/change-password',
        {'current_password': current, 'new_password': next}, token: t);
  }
}
