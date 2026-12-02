import 'package:business_manager/features/fuel/status/upload_status_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rows = [
    {'id': 1, 'status': 'approved', 'reviewedAt': '2026-11-01T10:00:00Z'},
    {'id': 2, 'status': 'declined', 'uploadedAt': '2026-11-03T10:00:00Z'},
    {'id': 3, 'status': 'pending_review', 'uploadedAt': '2026-11-02T10:00:00Z'},
    {'id': 4},
  ];

  test('newest first by review or upload time', () {
    expect(sortUploadsNewestFirst(rows).map((r) => r['id']).toList(), [2, 3, 1, 4]);
  });

  test('filters and counts treat a missing status as declined', () {
    expect(filterUploads(rows, null).length, 4);
    expect(filterUploads(rows, 'declined').map((r) => r['id']).toList(), [2, 4]);
    final c = uploadCounts(rows);
    expect(c['declined'], 2);
    expect(c['approved'], 1);
    expect(c['faulty'], 0);
  });

  test('who can reregister and who can view', () {
    expect(canReregisterUpload('declined'), isTrue);
    expect(canReregisterUpload('faulty'), isTrue);
    expect(canReregisterUpload('approved'), isFalse);
    expect(canViewUploadStatus(role: 'pump_operator', isOwner: false), isTrue);
    expect(canViewUploadStatus(role: 'fuel_manager', isOwner: false), isTrue);
    expect(canViewUploadStatus(role: 'cashier', isOwner: false), isFalse);
    expect(canViewUploadStatus(role: 'cashier', isOwner: true), isTrue);
  });

  test('labels', () {
    expect(uploadStatusLabel('pending_review'), 'Waiting for review');
    expect(uploadStatusLabel('faulty'), 'Marked faulty');
    expect(uploadStatusLabel(''), 'Declined');
  });
}
