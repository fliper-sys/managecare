import 'package:business_manager/features/fuel/uploads/dispute_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only changed figures are sent, as snake_case columns', () {
    final row = {'openingVolume': 100, 'closingVolume': '150.5', 'posAmount': 20};
    final u = adjustUpdates(row, {'openingVolume': '100', 'closingVolume': '151', 'posAmount': '', 'cashAmount': '0'});
    expect(u, {'closing_volume': 151.0});
  });

  test('bad or blank text keeps the old value; new values on empty rows count', () {
    expect(adjustUpdates({'cashAmount': 5}, {'cashAmount': 'abc'}), isEmpty);
    expect(adjustUpdates({}, {'cashAmount': '1,200'}), {'cash_amount': 1200.0});
    expect(adjustUpdates({'cashAmount': 5}, {}), isEmpty);
  });

  test('labels and messages', () {
    expect(adjustFieldLabel('opening_volume'), 'Opening volume (digital)');
    expect(adjustFieldLabel('openingVolume'), 'Opening volume (digital)');
    expect(adjustFieldLabel('other'), 'other');
    expect(adjustActionLabel('resolved'), 'Resolved');
    expect(adjustActionLabel('x'), 'x');
    expect(adjustResultMessage(resolve: true, changed: false), contains('resolved'));
    expect(adjustResultMessage(resolve: false, changed: false), 'No changes made');
    expect(adjustResultMessage(resolve: false, changed: true), 'Adjustment saved');
    expect(adjustFields.length, 9);
  });
}
