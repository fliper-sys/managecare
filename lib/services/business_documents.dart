import 'dart:convert';

import 'managecare_api_client.dart';

/// Per-business document collection on the ManageCare API.
///
/// Replaces Firestore `businesses/{businessId}/{collection}`. Records come
/// back as maps with an `id` plus `created_at` / `updated_at` strings, like
/// the Firestore code expected (`{...doc.data(), 'id': doc.id}`).
class BusinessDocs {
  BusinessDocs(this.businessId, this.collection, {ManagecareApiClient? client})
      : platform = false,
        _client = client ?? ManagecareApiClient.instance;

  /// A platform-level collection that belongs to the signed-in user (and to
  /// platform admins), such as installation requests. Not tied to a business.
  BusinessDocs.platform(this.collection, {ManagecareApiClient? client})
      : businessId = '',
        platform = true,
        _client = client ?? ManagecareApiClient.instance;

  final bool platform;
  final String businessId;
  final String collection;
  final ManagecareApiClient _client;

  String get _base => platform
      ? '/api/platform-documents/${Uri.encodeComponent(collection)}'
      : '/api/documents/$businessId/${Uri.encodeComponent(collection)}';
  String _doc(String id) => '$_base/${Uri.encodeComponent(id)}';

  /// Lists documents, newest first by default. [where] matches top-level
  /// fields exactly. [orderBy] sorts on this device (the API has no field sort).
  Future<List<Map<String, dynamic>>> list({
    Map<String, Object?>? where,
    String? orderBy,
    bool descending = false,
    int? limit,
  }) async {
    final res = await _client.get(_base, query: {
      if (where != null && where.isNotEmpty) 'where': jsonEncode(where),
      if (limit != null && orderBy == null) 'limit': '$limit',
    });
    final rows = (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (orderBy != null) {
      rows.sort((a, b) {
        final c = _compare(a[orderBy], b[orderBy]);
        return descending ? -c : c;
      });
      if (limit != null && rows.length > limit) {
        return rows.sublist(0, limit);
      }
    }
    return rows;
  }

  Future<Map<String, dynamic>?> get(String id) async {
    try {
      final res = await _client.get(_doc(id));
      return Map<String, dynamic>.from(res as Map);
    } on ManagecareApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Creates a document and returns its id (like Firestore `add`).
  Future<String> add(Map<String, dynamic> data) async {
    final res = await _client.post(_base, body: {'data': clean(data)});
    return (res as Map)['id'] as String;
  }

  /// Creates or replaces a document (like Firestore `doc(id).set(data)`).
  Future<void> set(String id, Map<String, dynamic> data) async {
    await _client.put(_doc(id), body: {'data': clean(data)});
  }

  /// Updates some fields (like `set(data, SetOptions(merge: true))`). Creates
  /// the document if it does not exist yet.
  Future<void> merge(String id, Map<String, dynamic> data) async {
    try {
      await _client.patch(_doc(id), body: {'data': clean(data)});
    } on ManagecareApiException catch (e) {
      if (e.statusCode != 404) rethrow;
      await set(id, data);
    }
  }

  Future<void> delete(String id) async {
    await _client.delete(_doc(id));
  }

  /// Makes a map safe to send: DateTime becomes an ISO string, nested maps
  /// and lists are cleaned, and server-owned keys are dropped.
  static Map<String, dynamic> clean(Map<String, dynamic> data) {
    final out = <String, dynamic>{};
    data.forEach((k, v) {
      if (k == 'id' || k == 'created_at' || k == 'updated_at') return;
      out[k] = _plain(v);
    });
    return out;
  }

  static dynamic _plain(dynamic v) {
    if (v is DateTime) return v.toUtc().toIso8601String();
    if (v is Map) {
      return v.map((k, x) => MapEntry(k.toString(), _plain(x)));
    }
    if (v is Iterable) return v.map(_plain).toList();
    // Firestore Timestamp and similar types expose toDate().
    try {
      final d = (v as dynamic).toDate();
      if (d is DateTime) return d.toUtc().toIso8601String();
    } catch (_) {}
    return v;
  }

  static int _compare(dynamic a, dynamic b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    if (a is num && b is num) return a.compareTo(b);
    return a.toString().compareTo(b.toString());
  }
}
