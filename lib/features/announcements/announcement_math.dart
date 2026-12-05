/// Pure rules for news and messages: what is live, in what order, how long is
/// left, and what the admin's duration choices mean. No Flutter, no network.
library;

enum AnnouncementKind { news, message, promo, alert, maintenance }

extension AnnouncementKindX on AnnouncementKind {
  String get label => switch (this) {
        AnnouncementKind.news => 'News',
        AnnouncementKind.message => 'Message',
        AnnouncementKind.promo => 'Offer',
        AnnouncementKind.alert => 'Alert',
        AnnouncementKind.maintenance => 'Maintenance',
      };
}

AnnouncementKind kindFrom(Object? v) => AnnouncementKind.values.firstWhere((k) => k.name == '$v', orElse: () => AnnouncementKind.news);

/// live: showing now. scheduled: starts later. expired: ran out. ended: the
/// admin ended it.
enum AnnouncementStatus { live, scheduled, expired, ended }

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    this.kind = AnnouncementKind.news,
    this.pinned = false,
    this.priority = 0,
    this.isActive = true,
    required this.startsAt,
    this.expiresAt,
    this.audience = const [],
  });

  final String id, title, body;
  final AnnouncementKind kind;
  final bool pinned, isActive;
  final int priority;
  final DateTime startsAt;
  final DateTime? expiresAt;
  final List<String> audience;

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        body: '${j['body'] ?? ''}',
        kind: kindFrom(j['kind']),
        pinned: j['pinned'] == true,
        priority: (j['priority'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] != false && j['isActive'] != false,
        startsAt: DateTime.tryParse('${j['starts_at'] ?? j['startsAt'] ?? ''}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
        expiresAt: DateTime.tryParse('${j['expires_at'] ?? j['expiresAt'] ?? ''}')?.toLocal(),
        audience: [for (final a in (j['audience'] as List? ?? const [])) '$a'],
      );

  AnnouncementStatus statusAt(DateTime now) {
    if (!isActive) return AnnouncementStatus.ended;
    if (startsAt.isAfter(now)) return AnnouncementStatus.scheduled;
    if (expiresAt != null && !expiresAt!.isAfter(now)) return AnnouncementStatus.expired;
    return AnnouncementStatus.live;
  }

  bool liveAt(DateTime now) => statusAt(now) == AnnouncementStatus.live;
}

/// The device clock can be wrong. Measured once per fetch: add this to the
/// device time to get server time.
Duration clockSkew(DateTime serverTime, DateTime deviceNow) => serverTime.difference(deviceNow);

/// Live announcements for the carousel: not dismissed, pinned first, then
/// higher priority, then newest start.
List<Announcement> carouselItems(Iterable<Announcement> all, DateTime now, {Set<String> dismissed = const {}}) {
  final live = all.where((a) => a.liveAt(now) && !dismissed.contains(a.id)).toList();
  live.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    if (a.priority != b.priority) return b.priority.compareTo(a.priority);
    return b.startsAt.compareTo(a.startsAt);
  });
  return live;
}

/// The soonest moment the carousel needs to change by itself (an item runs
/// out or a scheduled one starts), or null when nothing will change.
DateTime? nextChange(Iterable<Announcement> all, DateTime now) {
  DateTime? best;
  void consider(DateTime? t) {
    if (t != null && t.isAfter(now) && (best == null || t.isBefore(best!))) best = t;
  }

  for (final a in all) {
    if (!a.isActive) continue;
    consider(a.startsAt);
    consider(a.expiresAt);
  }
  return best;
}

/// "2d 4h left", "3h 5m left", "12m left", "Under a minute left"; '' for no end.
String timeLeftLabel(DateTime? expiresAt, DateTime now) {
  if (expiresAt == null) return '';
  final d = expiresAt.difference(now);
  if (d.inSeconds <= 0) return 'Ended';
  if (d.inMinutes < 1) return 'Under a minute left';
  if (d.inHours < 1) return '${d.inMinutes}m left';
  if (d.inDays < 1) {
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours}h left' : '${d.inHours}h ${m}m left';
  }
  final h = d.inHours % 24;
  return h == 0 ? '${d.inDays}d left' : '${d.inDays}d ${h}h left';
}

/// How long an announcement stays up, as the admin picks it.
class DurationChoice {
  const DurationChoice(this.label, this.minutes);
  final String label;

  /// null means it stays until the admin ends it.
  final int? minutes;
}

const durationChoices = <DurationChoice>[
  DurationChoice('30 minutes', 30),
  DurationChoice('1 hour', 60),
  DurationChoice('6 hours', 360),
  DurationChoice('1 day', 1440),
  DurationChoice('3 days', 4320),
  DurationChoice('7 days', 10080),
  DurationChoice('30 days', 43200),
  DurationChoice('Until I end it', null),
];

/// Extra time the admin can add to a running announcement.
const extendChoices = <DurationChoice>[
  DurationChoice('+1 hour', 60),
  DurationChoice('+1 day', 1440),
  DurationChoice('+7 days', 10080),
];

DateTime? expiryFor(DateTime start, DurationChoice c) => c.minutes == null ? null : start.add(Duration(minutes: c.minutes!));

String statusLabel(AnnouncementStatus s) => switch (s) {
      AnnouncementStatus.live => 'Live',
      AnnouncementStatus.scheduled => 'Scheduled',
      AnnouncementStatus.expired => 'Expired',
      AnnouncementStatus.ended => 'Ended',
    };

/// Limits the server enforces, so the form can warn first.
const maxTitle = 80;
const maxBody = 400;

Map<String, String> validateAnnouncement({required String title, required String body, DateTime? start, DateTime? end}) => {
      if (title.trim().isEmpty) 'title': 'Add a title' else if (title.trim().length > maxTitle) 'title': 'Keep the title under $maxTitle characters',
      if (body.trim().isEmpty) 'body': 'Add a message' else if (body.trim().length > maxBody) 'body': 'Keep the message under $maxBody characters',
      if (start != null && end != null && !end.isAfter(start)) 'end': 'The end must be after the start',
    };

/// Next carousel page, wrapping round.
int nextPage(int current, int count) => count <= 1 ? 0 : (current + 1) % count;

/// Business type as the server matches it.
String audienceKey(String businessType) => businessType.trim().toLowerCase();
