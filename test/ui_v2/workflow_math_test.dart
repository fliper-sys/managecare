import 'package:business_manager/features/inventory/bakery/workflow_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('approval roles', () {
    expect(canApproveRole('Manager '), isTrue);
    expect(canApproveRole('sub_admin'), isTrue);
    expect(canApproveRole('baker'), isFalse);
    expect(canApproveRole('baker', isOwner: true), isTrue);
  });

  test('resolved drops pending, keeps order', () {
    final r = resolved([{'id': 1, 'status': 'approved'}, {'id': 2, 'status': 'pending'}, {'id': 3}, {'id': 4, 'status': 'rejected'}]);
    expect(r.map((e) => e['id']), [1, 3, 4]);
  });

  test('quantity and state', () {
    expect(positiveQuantity(' 2.5 '), 2.5);
    expect(positiveQuantity('0'), isNull);
    expect(positiveQuantity('x'), isNull);
    expect(stateOf({'status': 'PENDING'}), RecordState.pending);
    expect(stateOf({}), RecordState.approved);
  });

  test('dates and lines', () {
    expect(requestDate('2026-03-04T09:05:00'), '4/3/2026 09:05');
    expect(requestDate('nope'), 'Date unavailable');
    expect(recordLines({'quantity': 2, 'unit': 'kg', 'reason': 'Damaged', 'createdAt': 'x'}, spoilage: true), ['Quantity: 2.00 kg', 'Reason: Damaged', 'Submitted: Date unavailable']);
    expect(recordLines({'quantity': 1, 'bakerName': 'Ada', 'notes': 'n'}, spoilage: false).contains('Assigned to: Ada'), isTrue);
  });

  test('picker search', () {
    final items = [{'name': 'Flour', 'sku': 'F1'}, {'name': 'Yeast', 'sku': 'Y2'}];
    expect(pickable(items, 'y2').length, 1);
    expect(pickable(items, '').length, 2);
  });
}
