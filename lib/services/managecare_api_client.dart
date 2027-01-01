import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/config/supabase_config.dart';
import 'device_logger_service.dart';
import 'backend_session.dart';
import 'supabase_auth_interceptor.dart';

/// Thrown when the backend returns a non-2xx response.
class ManagecareApiException implements Exception {
  final int statusCode;
  final String message;

  ManagecareApiException(this.statusCode, this.message);

  @override
  String toString() => 'ManagecareApiException($statusCode): $message';
}

/// Thin REST client for the custom ManageCare backend's `/api/*` routes.
///
/// Every business-scoped provider needs the same handful of things: attach
/// the current session's bearer token, build `/api/<resource>/<businessId>`
/// URLs, decode JSON, and turn `{error: "..."}` responses into a catchable
/// exception. This centralizes that instead of every provider re-implementing
/// its own HTTP plumbing.
class ManagecareApiClient {
  static final ManagecareApiClient instance = ManagecareApiClient._();
  ManagecareApiClient._();

  static const String _baseUrl = SupabaseConfig.url;

  final SupabaseSessionTokens _legacyTokens =
      SupabaseSessionTokens(Supabase.instance.client);

  /// Prefers the new backend session; falls back to the legacy Supabase
  /// session only while a user has not yet signed in through /api/auth.
  Future<String?> _accessToken({bool forceRefresh = false}) async {
    final session = BackendSession.instance;
    await session.load();
    if (session.isSignedIn) {
      return session.accessToken(forceRefresh: forceRefresh);
    }
    return _legacyTokens.accessToken(forceRefresh: forceRefresh);
  }

  Map<String, String> _headers(String? token) => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<http.Response> _send(
    Future<http.Response> Function(String? token) request, {
    String? bearer,
  }) async {
    // An explicit bearer (a marketer's own token) is used as is: it is not
    // the signed-in user's session, so it is never refreshed from it.
    if (bearer != null) return request(bearer);
    final token = await _accessToken();
    final response = await request(token);
    if (response.statusCode != 401) return response;
    String? refreshed;
    try {
      refreshed = await _accessToken(forceRefresh: true);
    } catch (_) {
      return response;
    }
    if (refreshed == null || refreshed.isEmpty || refreshed == token) {
      return response;
    }
    return request(refreshed);
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final cleanQuery = query?.map(
      (key, value) => MapEntry(key, value?.toString() ?? ''),
    )?..removeWhere((key, value) => value.isEmpty);
    return Uri.parse('$_baseUrl$path').replace(
      queryParameters: cleanQuery?.isNotEmpty == true ? cleanQuery : null,
    );
  }

  dynamic _decode(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      try {
        return jsonDecode(response.body);
      } on FormatException catch (error) {
        final request = response.request;
        final path = request?.url.path.replaceAll(
              RegExp(
                r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
              ),
              '<id>',
            ) ??
            'unknown endpoint';
        final bodyStart = response.body.trimLeft();
        final responseKind = bodyStart.startsWith('![](')
            ? 'Markdown image content'
            : 'non-JSON content';
        DeviceLoggerService.capture(
          'API response parsing failed: ${request?.method ?? 'unknown method'} '
          '$path returned HTTP ${response.statusCode}, '
          'content-type=${response.headers['content-type'] ?? 'unknown'}, '
          '$responseKind (${response.body.length} characters)',
          severity: 'ERROR',
        );
        throw FormatException(
          'Expected JSON from ${request?.method ?? 'unknown method'} $path, '
          'but received $responseKind',
          error.source,
          error.offset,
        );
      }
    }
    String message = 'Request failed (${response.statusCode})';
    try {
      final body = jsonDecode(response.body);
      if (body is Map && body['error'] != null) {
        message = body['error'].toString();
      }
    } catch (_) {
      // Non-JSON error body - keep the generic message.
    }
    throw ManagecareApiException(response.statusCode, message);
  }

  Future<dynamic> get(String path,
      {Map<String, dynamic>? query, String? bearer}) async {
    final response = await _send(
      (token) => http.get(_uri(path, query), headers: _headers(token)),
      bearer: bearer,
    );
    return _decode(response);
  }

  Future<dynamic> post(String path, {Object? body, String? bearer}) async {
    final response = await _send(
      (token) => http.post(
        _uri(path),
        headers: _headers(token),
        body: body != null ? jsonEncode(body) : null,
      ),
      bearer: bearer,
    );
    return _decode(response);
  }

  Future<dynamic> put(String path, {Object? body, String? bearer}) async {
    final response = await _send(
      (token) => http.put(
        _uri(path),
        headers: _headers(token),
        body: body != null ? jsonEncode(body) : null,
      ),
      bearer: bearer,
    );
    return _decode(response);
  }

  Future<dynamic> patch(String path, {Object? body, String? bearer}) async {
    final response = await _send(
      (token) => http.patch(
        _uri(path),
        headers: _headers(token),
        body: body != null ? jsonEncode(body) : null,
      ),
      bearer: bearer,
    );
    return _decode(response);
  }

  Future<dynamic> delete(String path) async {
    final response = await _send(
      (token) => http.delete(_uri(path), headers: _headers(token)),
    );
    return _decode(response);
  }
}
