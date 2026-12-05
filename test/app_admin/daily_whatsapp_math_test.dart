import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/app_admin/sub_admin/daily_whatsapp_math.dart';
import 'package:business_manager/app_admin/admin_top_menu.dart';

void main() {
  test('isSubAdmin reads roleKey either casing', () {
    expect(isSubAdmin({'roleKey': 'sub_admin'}), true);
    expect(isSubAdmin({'role_key': 'SUB_ADMIN'}), true);
    expect(isSubAdmin({'roleKey': 'tester'}), false);
    expect(isSubAdmin(null), false);
  });

  test('waPhone normalises Nigerian numbers', () {
    expect(waPhone('0803 123 4567'), '2348031234567');
    expect(waPhone('+234 803 123 4567'), '2348031234567');
    expect(waPhone('8031234567'), '2348031234567');
    expect(waPhone('abc'), '');
    expect(waPhone(''), '');
  });

  test('filterBusinesses matches name, type and phone', () {
    final all = [
      {'name': 'Alpha Pharmacy', 'business_type': 'pharmacy', 'phone': '0801'},
      {'name': 'Beta Fuel', 'business_type': 'petroleum', 'phone': '0802'},
    ];
    expect(filterBusinesses(all, '').length, 2);
    expect(filterBusinesses(all, 'fuel').single['name'], 'Beta Fuel');
    expect(filterBusinesses(all, 'PETRO').single['name'], 'Beta Fuel');
    expect(filterBusinesses(all, '0801').single['name'], 'Alpha Pharmacy');
  });

  test('dailyMessage includes totals, growth, top items and breakdown', () {
    final m = dailyMessage(businessName: 'Shop', date: DateTime(2026, 12, 5), data: {
      'totalSales': 1000,
      'previousDayTotal': 800,
      'transactionCount': 3,
      'items': {'Rice': {'quantity': 2, 'sales': 600}, 'Beans': {'quantity': 1, 'sales': 400}},
      'cashierTotals': {'Ada': 1000},
      'paymentMethodTotals': {'cash': 750, 'transfer': 250},
    });
    expect(m, contains('Daily Sales Summary for Shop'));
    expect(m, contains('Date: 05/12/2026'));
    expect(m, contains('Total Sales: ₦1000.00'));
    expect(m, contains('▲ 25.0% vs yesterday'));
    expect(m.indexOf('Rice'), lessThan(m.indexOf('Beans')));
    expect(m, contains('- cash: ₦750.00 (75.0%)'));
  });

  test('dailyMessage handles no sales yesterday and empty data', () {
    final m = dailyMessage(businessName: 'X', date: DateTime(2026, 1, 2), data: {});
    expect(m, contains('Growth: N/A'));
    expect(m, isNot(contains('Top Items')));
  });

  test('dailyWebhook prefers top level then settings', () {
    expect(dailyWebhook({'dailyReportWebhook': ' https://a '}), 'https://a');
    expect(dailyWebhook({'settings': {'dailyReportWebhook': 'https://b'}}), 'https://b');
    expect(dailyWebhook({'settings': {}}), null);
  });

  test('top menu columns by width', () {
    expect(AdminTopMenuColumns.forWidth(360), 2);
    expect(AdminTopMenuColumns.forWidth(700), 3);
    expect(AdminTopMenuColumns.forWidth(1000), 4);
  });
}
