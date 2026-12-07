import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/customers/customer_details_math.dart';

class _Ts {
  _Ts(this.d);
  final DateTime d;
  DateTime toDate() => d;
}

void main() {
  test('names and initials', () {
    expect(detailName({'fullName': 'Ada Obi'}), 'Ada Obi');
    expect(detailName({'name': 'Chi'}), 'Chi');
    expect(detailName({}), 'Unknown');
    expect(initialsOf('ada obi okoro'), 'AO');
    expect(initialsOf('  '), 'C');
    expect(detailValue(''), 'N/A');
    expect(detailValue(' x '), 'x');
  });
  test('active flag accepts bool and int', () {
    expect(isActiveCustomer({}), isTrue);
    expect(isActiveCustomer({'isActive': 0}), isFalse);
    expect(isActiveCustomer({'isActive': false}), isFalse);
    expect(isActiveCustomer({'isActive': 1}), isTrue);
  });
  test('stats fall back like the old screen', () {
    expect(orderCount({'totalTransactions': 4}), 4);
    expect(orderCount({'totalOrders': '7', 'totalTransactions': 4}), 7);
    expect(totalSpent({'totalSpent': '1500.5'}), 1500.5);
    expect(totalSpent({'totalPurchases': 20, 'totalSpent': 5}), 20);
    expect(loyaltyPoints({'loyaltyPoints': 12.0}), 12);
  });
  test('dates', () {
    expect(toDate(_Ts(DateTime(2026, 3, 4)))!.month, 3);
    expect(toDate('2026-01-02')!.day, 2);
    expect(toDate('nope'), isNull);
    expect(dayLabel(DateTime(2026, 3, 4)), '04 Mar 2026');
    expect(dayLabel(null), 'Unknown');
    expect(timeLabel(DateTime(2026, 1, 1, 0, 5)), '12:05 AM');
    expect(timeLabel(DateTime(2026, 1, 1, 15, 30)), '03:30 PM');
  });
  test('purchases sort newest first and average', () {
    final lines = sortedPurchases([
      {'saleId': 'a', 'total': 100, 'createdAt': '2026-01-01', 'items': [1, 2]},
      {'orderId': 'b', 'totalAmount': '300', 'createdAt': '2026-02-01', 'paymentMethod': 'cash'},
      {'saleId': 'c', 'total': 200},
    ]);
    expect(lines.map((l) => l.id), ['b', 'a', 'c']);
    expect(lines[0].method, 'CASH');
    expect(lines[1].itemCount, 2);
    expect(averageSale(lines), 200);
    expect(averageSale(const []), 0);
  });
}
