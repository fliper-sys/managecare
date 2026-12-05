import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/stores/stores_math.dart';

void main() {
  test('tier1 is limited to one store', () {
    expect(storeLimitReached('tier1', 0), false);
    expect(storeLimitReached('Tier1', 1), true);
    expect(storeLimitReached('tier2', 5), false);
    expect(storeLimitReached(null, 3), false);
  });
  test('store and supplier validation', () {
    expect(validateStore(name: '', location: ' ').keys, ['name', 'location']);
    expect(validateStore(name: 'A', location: 'B'), isEmpty);
    expect(validateSupplier(name: 'a', contact: '', email: '').keys, ['contact', 'email']);
    expect(validateSupplier(name: 'a', contact: '1', email: 'e'), isEmpty);
  });
  test('helpers', () {
    expect(orNull('  '), null);
    expect(orNull(' x '), 'x');
    expect(initialOf(''), 'S');
    expect(initialOf('acme'), 'A');
  });
}
