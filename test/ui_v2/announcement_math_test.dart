import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/announcements/announcement_math.dart';

Announcement a(String id, {DateTime? start, DateTime? end, bool pinned = false, int priority = 0, bool active = true, AnnouncementKind kind = AnnouncementKind.news}) =>
    Announcement(id: id, title: id, body: 'b', startsAt: start ?? DateTime(2026, 1, 1), expiresAt: end, pinned: pinned, priority: priority, isActive: active, kind: kind);

void main() {
  final now = DateTime(2026, 12, 5, 12);

  test('status', () {
    expect(a('x').statusAt(now), AnnouncementStatus.live);
    expect(a('x', start: now.add(const Duration(hours: 1))).statusAt(now), AnnouncementStatus.scheduled);
    expect(a('x', end: now).statusAt(now), AnnouncementStatus.expired);
    expect(a('x', end: now.subtract(const Duration(seconds: 1))).statusAt(now), AnnouncementStatus.expired);
    expect(a('x', end: now.add(const Duration(seconds: 1))).statusAt(now), AnnouncementStatus.live);
    expect(a('x', active: false).statusAt(now), AnnouncementStatus.ended);
  });

  test('carousel keeps only live, undismissed, in order', () {
    final items = carouselItems([
      a('old', start: DateTime(2026, 1, 1)),
      a('new', start: DateTime(2026, 6, 1)),
      a('pin', pinned: true),
      a('hi', priority: 5),
      a('gone', end: now.subtract(const Duration(minutes: 1))),
      a('later', start: now.add(const Duration(days: 1))),
      a('off', active: false),
      a('dis'),
    ], now, dismissed: {'dis'});
    expect(items.map((e) => e.id), ['pin', 'hi', 'new', 'old']);
  });

  test('nextChange picks the soonest future start or end', () {
    final list = [
      a('a', end: now.add(const Duration(hours: 3))),
      a('b', end: now.add(const Duration(minutes: 10))),
      a('c', start: now.add(const Duration(minutes: 5))),
      a('d', end: now.subtract(const Duration(hours: 1))),
      a('e', active: false, end: now.add(const Duration(minutes: 1))),
    ];
    expect(nextChange(list, now), now.add(const Duration(minutes: 5)));
    expect(nextChange([a('x')], now), isNull);
  });

  test('time left label', () {
    String f(Duration d) => timeLeftLabel(now.add(d), now);
    expect(timeLeftLabel(null, now), '');
    expect(f(Duration.zero), 'Ended');
    expect(f(const Duration(seconds: 30)), 'Under a minute left');
    expect(f(const Duration(minutes: 12)), '12m left');
    expect(f(const Duration(hours: 3)), '3h left');
    expect(f(const Duration(hours: 3, minutes: 5)), '3h 5m left');
    expect(f(const Duration(days: 2)), '2d left');
    expect(f(const Duration(days: 2, hours: 4)), '2d 4h left');
  });

  test('duration choices', () {
    expect(durationChoices.first.minutes, 30);
    expect(durationChoices.last.minutes, isNull);
    expect(expiryFor(now, const DurationChoice('1 day', 1440)), now.add(const Duration(days: 1)));
    expect(expiryFor(now, durationChoices.last), isNull);
  });

  test('clock skew corrects a wrong device clock', () {
    final skew = clockSkew(DateTime(2026, 12, 5, 12), DateTime(2026, 12, 5, 11));
    expect(skew, const Duration(hours: 1));
    expect(DateTime(2026, 12, 5, 11).add(skew), DateTime(2026, 12, 5, 12));
  });

  test('fromJson reads server rows', () {
    final x = Announcement.fromJson({'id': 'i', 'title': 'T', 'body': 'B', 'kind': 'alert', 'pinned': true, 'priority': 3, 'starts_at': '2026-12-01T10:00:00Z', 'expires_at': '2026-12-09T10:00:00Z', 'audience': ['retail'], 'is_active': true});
    expect(x.kind, AnnouncementKind.alert);
    expect(x.pinned, true);
    expect(x.expiresAt!.toUtc(), DateTime.utc(2026, 12, 9, 10));
    expect(x.audience, ['retail']);
    expect(Announcement.fromJson({'id': '1', 'kind': 'weird'}).kind, AnnouncementKind.news);
    expect(Announcement.fromJson({'id': '1'}).expiresAt, isNull);
  });

  test('validation', () {
    expect(validateAnnouncement(title: '', body: '').keys, ['title', 'body']);
    expect(validateAnnouncement(title: 'a' * 81, body: 'b').keys, ['title']);
    expect(validateAnnouncement(title: 'a', body: 'b' * 401).keys, ['body']);
    expect(validateAnnouncement(title: 'a', body: 'b', start: now, end: now).keys, ['end']);
    expect(validateAnnouncement(title: 'a', body: 'b', start: now, end: now.add(const Duration(hours: 1))), isEmpty);
  });

  test('nextPage wraps', () {
    expect(nextPage(0, 3), 1);
    expect(nextPage(2, 3), 0);
    expect(nextPage(0, 1), 0);
    expect(nextPage(0, 0), 0);
  });
}
