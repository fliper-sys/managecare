import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/customers/customer_math.dart';

void main() {
  final all = [
    {'id': '1', 'fullName': 'Ada Obi', 'phoneNumber': '0801', 'email': 'ada@x.com'},
    {'id': '2', 'name': 'Ben', 'phone': '0802'},
  ];
  test('filter by name, phone, email; blank returns all', () {
    expect(filterCustomers(all, '').length, 2);
    expect(filterCustomers(all, 'ADA').single['id'], '1');
    expect(filterCustomers(all, '0802').single['id'], '2');
    expect(filterCustomers(all, 'x.com').single['id'], '1');
    expect(filterCustomers(all, 'zzz'), isEmpty);
  });
  test('display fallbacks', () {
    expect(customerName({'name': 'B'}), 'B');
    expect(customerName({}), 'Unknown');
    expect(customerPhone({}), 'N/A');
    expect(purchasesLabel(null), 'NGN 0');
    expect(purchasesLabel(1500), 'NGN 1500');
  });
  test('validation', () {
    expect(validateCustomer(name: '', email: '', phone: '').keys, ['name', 'phone']);
    expect(validateCustomer(name: 'a', email: 'bad', phone: '1')['email'], isNotNull);
    expect(validateCustomer(name: 'a', email: 'a@b.com', phone: '1'), isEmpty);
    expect(validateCustomer(name: 'a', email: '', phone: '1'), isEmpty);
  });
  test('payload and local copy', () {
    final now = DateTime(2026, 12, 5);
    const i = CustomerInput(name: ' Ada ', phone: ' 080 ', isVip: true, type: 'Business');
    final p = customerPayload('b1', i, now);
    expect(p['fullName'], 'Ada');
    expect(p['phoneNumber'], '080');
    expect(p['isVip'], true);
    expect(p['customerType'], 'Business');
    expect(p['totalPurchases'], 0);
    final l = localCustomer('b1', 'x', i, now, synced: false);
    expect(l['syncStatus'], 'pending');
    expect(l['isActive'], 1);
    expect(localCustomer('b1', 'x', i, now, synced: true)['syncStatus'], 'synced');
  });
}
