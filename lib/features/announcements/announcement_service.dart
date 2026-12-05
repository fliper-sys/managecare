import 'package:shared_preferences/shared_preferences.dart';

import '../../services/managecare_api_client.dart';
import 'announcement_math.dart';

class ActiveAnnouncements {
  const ActiveAnnouncements(this.items, this.skew);
  final List<Announcement> items;

  /// Add to the device clock to get server time.
  final Duration skew;
}

/// Talks to `/api/announcements` (everyone) and `/api/admin/announcements`
/// (platform admin). No BuildContext in here.
class AnnouncementService {
  AnnouncementService({ManagecareApiClient? api}) : _api = api ?? ManagecareApiClient.instance;
  final ManagecareApiClient _api;

  static List<Announcement>? _cache; // last good answer, so a revisit never flashes empty
  static Duration _cacheSkew = Duration.zero;

  /// What the carousel last showed, or null before the first fetch.
  static ActiveAnnouncements? get cached => _cache == null ? null : ActiveAnnouncements(_cache!, _cacheSkew);

  Future<ActiveAnnouncements> fetchActive(String businessType) async {
    final res = await _api.get('/api/announcements/active', query: {'businessType': audienceKey(businessType)});
    final server = DateTime.tryParse('${res['serverTime'] ?? ''}');
    final skew = server == null ? Duration.zero : clockSkew(server, DateTime.now());
    final items = [for (final r in (res['data'] as List? ?? const [])) Announcement.fromJson(Map<String, dynamic>.from(r as Map))];
    _cache = items;
    _cacheSkew = skew;
    return ActiveAnnouncements(items, skew);
  }

  // ── Admin ────────────────────────────────────────────────────────────
  Future<ActiveAnnouncements> adminList() async {
    final res = await _api.get('/api/admin/announcements');
    final server = DateTime.tryParse('${res['serverTime'] ?? ''}');
    return ActiveAnnouncements(
      [for (final r in (res['data'] as List? ?? const [])) Announcement.fromJson(Map<String, dynamic>.from(r as Map))],
      server == null ? Duration.zero : clockSkew(server, DateTime.now()),
    );
  }

  /// [expiresAt] null with [untilRemoved] true keeps it up until ended.
  Future<void> save({
    String? id,
    required String title,
    required String body,
    required AnnouncementKind kind,
    required List<String> audience,
    required bool pinned,
    required int priority,
    DateTime? startsAt,
    DateTime? expiresAt,
    bool untilRemoved = false,
  }) {
    final payload = <String, dynamic>{
      'title': title.trim(),
      'body': body.trim(),
      'kind': kind.name,
      'audience': audience,
      'pinned': pinned,
      'priority': priority,
      if (startsAt != null) 'startsAt': startsAt.toUtc().toIso8601String(),
      if (untilRemoved) 'untilRemoved': true else if (expiresAt != null) 'expiresAt': expiresAt.toUtc().toIso8601String(),
    };
    return id == null ? _api.post('/api/admin/announcements', body: payload) : _api.put('/api/admin/announcements/$id', body: payload);
  }

  Future<void> extend(String id, int minutes) => _api.post('/api/admin/announcements/$id/extend', body: {'minutes': minutes});
  Future<void> end(String id) => _api.post('/api/admin/announcements/$id/end', body: {});
  Future<void> delete(String id) => _api.delete('/api/admin/announcements/$id');

  // ── Per-device dismissals ────────────────────────────────────────────
  static const _key = 'dismissed_announcements';

  Future<Set<String>> dismissed() async {
    try {
      return (await SharedPreferences.getInstance()).getStringList(_key)?.toSet() ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<void> dismiss(String id) async {
    try {
      final p = await SharedPreferences.getInstance();
      final list = (p.getStringList(_key) ?? []).toList()..add(id);
      // Keep the list from growing for ever: only the latest 200.
      await p.setStringList(_key, list.length > 200 ? list.sublist(list.length - 200) : list);
    } catch (_) {}
  }
}
