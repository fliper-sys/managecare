import 'package:business_manager/features/retail/reports/report_csv.dart';
import 'package:business_manager/features/retail/reports/report_data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final range = ReportRange(DateTime(2026, 11, 1), DateTime(2026, 11, 2));
  final data = ReportData(
    range: range,
    total: 1500.5,
    count: 2,
    daily: const [1000, 500.5],
    previousTotal: 0,
    payments: const [Slice('Cash', 1000, 1), Slice('Transfer', 500.5, 1)],
    stores: const [Slice('Main, Jos', 1500.5, 2)],
    products: const [ProductSlice('Rice "50kg"', 3, 1500.5), ProductSlice('Oil', 1.5, 0)],
    bestDayIndex: 0,
  );

  test('summary, daily and sections are written', () {
    final csv = reportCsv(data, businessName: 'Mama Ngozi');
    expect(csv, contains('Business,Mama Ngozi'));
    expect(csv, contains('From,2026-11-01'));
    expect(csv, contains('Total sales (NGN),1500.50'));
    expect(csv, contains('2026-11-02,500.50'));
    expect(csv, contains('Cash,1000.00,1'));
  });

  test('commas and quotes are escaped', () {
    final csv = reportCsv(data);
    expect(csv, contains('"Main, Jos",1500.50,2'));
    expect(csv, contains('"Rice ""50kg""",3,1500.50'));
    expect(csv, contains('Oil,1.5,0.00'));
  });

  test('rows end with CRLF and amounts carry no symbol', () {
    final csv = reportCsv(data);
    expect(csv.endsWith('\r\n'), isTrue);
    expect(csv.contains('₦'), isFalse);
  });
}
