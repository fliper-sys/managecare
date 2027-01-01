// A small, Firestore-shaped client backed by the ManageCare API.
//
// It lets code written for cloud_firestore keep its shape while the data lives
// in Postgres: swap the import of `package:cloud_firestore/cloud_firestore.dart`
// for this file and `FirebaseFirestore.instance` keeps working.
//
// Supported: businesses/{businessId}/{collection}[/{id}] for the collections
// the API allows (see the backend's src/business-documents/collections.ts).
// Anything else (top-level users, notifications, admin collections, nested
// sub-collections) throws [UnsupportedError] naming the path, so it can be
// moved to a proper API route instead of failing silently.
//
// Differences from Firestore:
// - Filters, ordering and limits run on the device, after fetching the
//   collection (the API filters by exact field values only).
// - snapshots() emits the current data, then refreshes every 20 seconds while
//   someone is listening. There is no live push.
// - Batches and transactions run their steps one after another and are not
//   atomic.
// - Server timestamps are set by the device clock.
import 'dart:async';
import 'dart:math';

import 'business_documents.dart';
import 'managecare_api_client.dart';

// ── Timestamp ────────────────────────────────────────────────────────────

class Timestamp implements Comparable<Timestamp> {
  Timestamp(this.seconds, this.nanoseconds);
  Timestamp.fromDate(DateTime d)
      : seconds = d.millisecondsSinceEpoch ~/ 1000,
        nanoseconds = (d.millisecondsSinceEpoch % 1000) * 1000000;
  Timestamp.fromMillisecondsSinceEpoch(int ms)
      : seconds = ms ~/ 1000,
        nanoseconds = (ms % 1000) * 1000000;
  Timestamp.now() : this.fromDate(DateTime.now());

  final int seconds;
  final int nanoseconds;

  int get millisecondsSinceEpoch => seconds * 1000 + nanoseconds ~/ 1000000;
  DateTime toDate() => DateTime.fromMillisecondsSinceEpoch(millisecondsSinceEpoch);

  @override
  int compareTo(Timestamp other) =>
      millisecondsSinceEpoch.compareTo(other.millisecondsSinceEpoch);
  @override
  bool operator ==(Object other) =>
      other is Timestamp && other.millisecondsSinceEpoch == millisecondsSinceEpoch;
  @override
  int get hashCode => millisecondsSinceEpoch.hashCode;
  @override
  String toString() => 'Timestamp(${toDate().toIso8601String()})';
}

// ── GeoPoint ─────────────────────────────────────────────────────────────

class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}

// ── FieldValue ───────────────────────────────────────────────────────────

class FieldValue {
  FieldValue._(this._kind, [this._arg]);
  final String _kind;
  final Object? _arg;

  static FieldValue serverTimestamp() => FieldValue._('ts');
  static FieldValue delete() => FieldValue._('del');
  static FieldValue increment(num n) => FieldValue._('inc', n);
  static FieldValue arrayUnion(List<dynamic> v) => FieldValue._('union', v);
  static FieldValue arrayRemove(List<dynamic> v) => FieldValue._('remove', v);
}

class SetOptions {
  const SetOptions({this.merge});
  final bool? merge;
}

// ── Conversions ──────────────────────────────────────────────────────────

final RegExp _isoUtc = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$');
final RegExp _dateKey = RegExp(
    r'(At|Date|Time|date|time|timestamp|Timestamp)$');

dynamic _fromApi(String key, dynamic v) {
  if (v is Map) {
    return v.map((k, x) => MapEntry(k.toString(), _fromApi(k.toString(), x)));
  }
  if (v is List) return v.map((x) => _fromApi(key, x)).toList();
  if (v is String && _isoUtc.hasMatch(v) && _dateKey.hasMatch(key)) {
    final d = DateTime.tryParse(v);
    if (d != null) return Timestamp.fromDate(d);
  }
  return v;
}

Map<String, dynamic> _readRow(Map<String, dynamic> row) {
  final out = <String, dynamic>{};
  row.forEach((k, v) {
    if (k == 'id') return;
    if (k == 'created_at' || k == 'updated_at') return;
    out[k] = _fromApi(k, v);
  });
  return out;
}

dynamic _toApi(dynamic v) {
  if (v is Timestamp) return v.toDate().toUtc().toIso8601String();
  if (v is DateTime) return v.toUtc().toIso8601String();
  if (v is Map) return v.map((k, x) => MapEntry(k.toString(), _toApi(x)));
  if (v is Iterable) return v.map(_toApi).toList();
  return v;
}

/// Applies FieldValue markers against [existing] (empty for a new document).
Map<String, dynamic> _resolve(
    Map<String, dynamic> existing, Map<String, dynamic> incoming) {
  final out = Map<String, dynamic>.from(existing);
  incoming.forEach((k, v) {
    if (v is FieldValue) {
      switch (v._kind) {
        case 'ts':
          out[k] = DateTime.now().toUtc().toIso8601String();
        case 'del':
          out.remove(k);
        case 'inc':
          final cur = out[k];
          out[k] = (cur is num ? cur : 0) + (v._arg as num);
        case 'union':
          final cur = List<dynamic>.from((out[k] as List?) ?? const []);
          for (final x in (v._arg as List)) {
            if (!cur.contains(x)) cur.add(x);
          }
          out[k] = cur;
        case 'remove':
          final cur = List<dynamic>.from((out[k] as List?) ?? const []);
          cur.removeWhere((x) => (v._arg as List).contains(x));
          out[k] = cur;
      }
    } else {
      out[k] = _toApi(v);
    }
  });
  return out;
}

bool _hasMarkers(Map<String, dynamic> m) => m.values.any((v) => v is FieldValue);

String _newId() {
  final r = Random.secure();
  const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  return List.generate(20, (_) => chars[r.nextInt(chars.length)]).join();
}

// ── Snapshots ────────────────────────────────────────────────────────────

class DocumentSnapshot<T extends Object?> {
  DocumentSnapshot._(this.reference, this._data);
  final DocumentReference<T> reference;
  final Map<String, dynamic>? _data;

  String get id => reference.id;
  bool get exists => _data != null;
  T? data() => _data as T?;
  dynamic get(Object field) => _data?[field];
  dynamic operator [](Object field) => _data?[field];
}

class QueryDocumentSnapshot<T extends Object?> extends DocumentSnapshot<T> {
  QueryDocumentSnapshot._(
      DocumentReference<T> ref, Map<String, dynamic> data)
      : super._(ref, data);
  @override
  T data() => _data as T;
}

class QuerySnapshot<T extends Object?> {
  QuerySnapshot._(this.docs);
  final List<QueryDocumentSnapshot<T>> docs;
  int get size => docs.length;
  bool get isEmpty => docs.isEmpty;
  List<QueryDocumentSnapshot<T>> get docChanges => docs;
}

// ── References ───────────────────────────────────────────────────────────

class FirebaseFirestore {
  FirebaseFirestore._();
  static final FirebaseFirestore instance = FirebaseFirestore._();

  CollectionReference<Map<String, dynamic>> collection(String path) =>
      CollectionReference._(_segments(path));

  DocumentReference<Map<String, dynamic>> doc(String path) =>
      DocumentReference._(_segments(path));

  WriteBatch batch() => WriteBatch._();

  Future<R> runTransaction<R>(
    Future<R> Function(Transaction tx) handler, {
    Duration timeout = const Duration(seconds: 30),
  }) =>
      handler(Transaction._());

  static List<String> _segments(String path) =>
      path.split('/').where((s) => s.isNotEmpty).toList();
}

Never _unsupported(List<String> path) => throw UnsupportedError(
    'Firestore path "${path.join('/')}" is not available any more. '
    'Only businesses/{id}/{collection} and a few per-user collections are served by the ManageCare API.');

class _Target {
  _Target(this.businessId, this.collection, {this.platform = false});
  final String businessId;
  final String collection;
  final bool platform;

  BusinessDocs get docs =>
      platform ? BusinessDocs.platform(collection) : BusinessDocs(businessId, collection);
}

/// Top-level collections the ManageCare API serves per user.
const _platformCollections = {
  'product_installation_requests',
  'installation_payments',
  'batch_operations',
};

_Target _target(List<String> collectionPath) {
  if (collectionPath.length == 1 &&
      _platformCollections.contains(collectionPath.first)) {
    return _Target('', collectionPath.first, platform: true);
  }
  if (collectionPath.length == 3 && collectionPath.first == 'businesses') {
    return _Target(collectionPath[1], collectionPath[2]);
  }
  _unsupported(collectionPath);
}

class DocumentReference<T extends Object?> {
  DocumentReference._(this._path);
  final List<String> _path;

  String get id => _path.last;
  String get path => _path.join('/');
  CollectionReference<T> get parent =>
      CollectionReference<T>._(_path.sublist(0, _path.length - 1));

  CollectionReference<Map<String, dynamic>> collection(String name) =>
      CollectionReference._([..._path, name]);

  BusinessDocs get _docs {
    return _target(_path.sublist(0, _path.length - 1)).docs;
  }

  Future<DocumentSnapshot<T>> get([Object? options]) async {
    // The business record itself: read from the businesses API.
    if (_path.length == 2 && _path.first == 'businesses') {
      try {
        final res = await ManagecareApiClient.instance.get('/api/businesses/$id');
        return DocumentSnapshot<T>._(this, Map<String, dynamic>.from(res as Map));
      } on ManagecareApiException catch (e) {
        if (e.statusCode == 404) return DocumentSnapshot<T>._(this, null);
        rethrow;
      }
    }
    final row = await _docs.get(id);
    return DocumentSnapshot<T>._(this, row == null ? null : _readRow(row));
  }

  Stream<DocumentSnapshot<T>> snapshots() => _poll(get);

  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (options?.merge == true) return _merge(data);
    await _docs.set(id, _resolve(const {}, data));
  }

  Future<void> update(Map<String, dynamic> data) async {
    final existing = await _docs.get(id);
    if (existing == null) {
      throw StateError('No document to update: $path');
    }
    await _merge(data, existing: existing);
  }

  Future<void> _merge(Map<String, dynamic> data,
      {Map<String, dynamic>? existing}) async {
    if (_hasMarkers(data)) {
      final cur = existing ?? await _docs.get(id) ?? <String, dynamic>{};
      final base = Map<String, dynamic>.from(cur)
        ..remove('id')
        ..remove('created_at')
        ..remove('updated_at');
      await _docs.set(id, _resolve(base, data));
    } else {
      await _docs.merge(id, _resolve(const {}, data));
    }
  }

  Future<void> delete() => _docs.delete(id);
}

class Query<T extends Object?> {
  Query._(this._path, [this._filters = const [], this._orders = const [], this._limit]);
  final List<String> _path;
  final List<bool Function(Map<String, dynamic>)> _filters;
  final List<(String, bool)> _orders;
  final int? _limit;

  Query<T> _with({
    List<bool Function(Map<String, dynamic>)>? filters,
    List<(String, bool)>? orders,
    int? limit,
  }) =>
      Query<T>._(_path, filters ?? _filters, orders ?? _orders, limit ?? _limit);

  Query<T> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? whereIn,
    bool? isNull,
  }) {
    final f = field.toString();
    bool Function(Map<String, dynamic>) test;
    if (isEqualTo != null) {
      test = (m) => _eq(m[f], isEqualTo);
    } else if (isNotEqualTo != null) {
      test = (m) => !_eq(m[f], isNotEqualTo);
    } else if (isLessThan != null) {
      test = (m) => m[f] != null && _cmp(m[f], isLessThan) < 0;
    } else if (isLessThanOrEqualTo != null) {
      test = (m) => m[f] != null && _cmp(m[f], isLessThanOrEqualTo) <= 0;
    } else if (isGreaterThan != null) {
      test = (m) => m[f] != null && _cmp(m[f], isGreaterThan) > 0;
    } else if (isGreaterThanOrEqualTo != null) {
      test = (m) => m[f] != null && _cmp(m[f], isGreaterThanOrEqualTo) >= 0;
    } else if (arrayContains != null) {
      test = (m) => m[f] is List && (m[f] as List).any((x) => _eq(x, arrayContains));
    } else if (whereIn != null) {
      test = (m) => whereIn.any((x) => _eq(m[f], x));
    } else if (isNull != null) {
      test = (m) => (m[f] == null) == isNull;
    } else {
      test = (_) => true;
    }
    return _with(filters: [..._filters, test]);
  }

  Query<T> orderBy(Object field, {bool descending = false}) =>
      _with(orders: [..._orders, (field.toString(), descending)]);

  Query<T> limit(int n) => _with(limit: n);

  Future<QuerySnapshot<T>> get([Object? options]) async {
    final t = _target(_path);
    final rows = await t.docs.list();
    final docs = <(Map<String, dynamic>, String)>[];
    for (final row in rows) {
      final id = row['id'] as String;
      final m = _readRow(row);
      if (_filters.every((f) => f(m))) docs.add((m, id));
    }
    if (_orders.isNotEmpty) {
      // Firestore leaves out documents that lack an ordered field.
      docs.removeWhere((d) => _orders.any((o) => d.$1[o.$1] == null));
      docs.sort((a, b) {
        for (final o in _orders) {
          final c = _cmp(a.$1[o.$1], b.$1[o.$1]);
          if (c != 0) return o.$2 ? -c : c;
        }
        return 0;
      });
    }
    var out = docs;
    if (_limit != null && out.length > _limit) out = out.sublist(0, _limit);
    return QuerySnapshot<T>._([
      for (final d in out)
        QueryDocumentSnapshot<T>._(DocumentReference<T>._([..._path, d.$2]), d.$1),
    ]);
  }

  Stream<QuerySnapshot<T>> snapshots() => _poll(get);
}

class CollectionReference<T extends Object?> extends Query<T> {
  CollectionReference._(List<String> path) : super._(path);

  String get id => _path.last;
  String get path => _path.join('/');

  DocumentReference<T> doc([String? id]) =>
      DocumentReference<T>._([..._path, id ?? _newId()]);

  Future<DocumentReference<T>> add(Map<String, dynamic> data) async {
    final t = _target(_path);
    final newId = await t.docs.add(_resolve(const {}, data));
    return DocumentReference<T>._([..._path, newId]);
  }
}

// ── Batches and transactions (sequential, not atomic) ─────────────────────

class WriteBatch {
  WriteBatch._();
  final List<Future<void> Function()> _ops = [];

  void set(DocumentReference ref, Map<String, dynamic> data, [SetOptions? o]) =>
      _ops.add(() => ref.set(data, o));
  void update(DocumentReference ref, Map<String, dynamic> data) =>
      _ops.add(() => ref.update(data));
  void delete(DocumentReference ref) => _ops.add(ref.delete);

  Future<void> commit() async {
    for (final op in _ops) {
      await op();
    }
  }
}

class Transaction {
  Transaction._();
  Future<DocumentSnapshot<T>> get<T extends Object?>(DocumentReference<T> ref) =>
      ref.get();
  Transaction set(DocumentReference ref, Map<String, dynamic> data,
      [SetOptions? o]) {
    _pending.add(() => ref.set(data, o));
    return this;
  }

  Transaction update(DocumentReference ref, Map<String, dynamic> data) {
    _pending.add(() => ref.update(data));
    return this;
  }

  Transaction delete(DocumentReference ref) {
    _pending.add(ref.delete);
    return this;
  }

  final List<Future<void> Function()> _pending = [];
}

// ── Helpers ──────────────────────────────────────────────────────────────

bool _eq(dynamic a, dynamic b) {
  if (a is Timestamp && b is Timestamp) return a == b;
  if (a is num && b is num) return a == b;
  return a == b;
}

int _cmp(dynamic a, dynamic b) {
  if (a == null && b == null) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  if (a is Timestamp && b is Timestamp) return a.compareTo(b);
  if (a is Timestamp && b is DateTime) return a.toDate().compareTo(b);
  if (a is DateTime && b is Timestamp) return a.compareTo(b.toDate());
  if (a is num && b is num) return a.compareTo(b);
  if (a is bool && b is bool) return (a ? 1 : 0).compareTo(b ? 1 : 0);
  return a.toString().compareTo(b.toString());
}

Stream<S> _poll<S>(Future<S> Function() fetch) {
  late StreamController<S> controller;
  Timer? timer;
  Future<void> tick() async {
    try {
      final v = await fetch();
      if (!controller.isClosed) controller.add(v);
    } catch (e, st) {
      if (!controller.isClosed) controller.addError(e, st);
    }
  }

  controller = StreamController<S>(
    onListen: () {
      tick();
      timer = Timer.periodic(const Duration(seconds: 20), (_) => tick());
    },
    onCancel: () {
      timer?.cancel();
      return controller.close();
    },
  );
  return controller.stream;
}
