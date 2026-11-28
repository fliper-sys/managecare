import 'package:flutter_test/flutter_test.dart';
import 'package:business_manager/features/retail/reports/report_data.dart';

Map<String, dynamic> sale(String day, double amount, {String pay = 'Cash', String? store, String status = 'completed', List<Map<String, dynamic>>? items}) => {
      'created_at': '${day}T10:00:00',
      'final_amount': amount,
      'payment_method': pay,
      'status': status,
      if (store != null) 'store_id': store,
      if (items != null) 'items': items,
    };

void main() {
  final now = DateTime(2026, 11, 10, 15);

  group('ranges', () {
    test('periods', () {
      final t = ReportRange.of(ReportPeriod.today, now);
      expect((t.start, t.end, t.days), (DateTime(2026, 11, 10), DateTime(2026, 11, 10), 1));
      final w = ReportRange.of(ReportPeriod.last7, now);
      expect((w.start, w.days), (DateTime(2026, 11, 4), 7));
      final m = ReportRange.of(ReportPeriod.month, now);
      expect((m.start, m.days), (DateTime(2026, 11, 1), 10));
    });

    test('previous period is the same length, directly before', () {
      final p = ReportRange.of(ReportPeriod.last7, now).previous;
      expect((p.start, p.end, p.days), (DateTime(2026, 10, 28), DateTime(2026, 11, 3), 7));
      final y = ReportRange.of(ReportPeriod.today, now).previous;
      expect((y.start, y.end), (DateTime(2026, 11, 9), DateTime(2026, 11, 9)));
    });
  });

  group('fromRows', () {
    final range = ReportRange.of(ReportPeriod.last7, now);
    final rows = [
      sale('2026-11-10', 5000, pay: 'Cash'),
      sale('2026-11-10', 2500.5, pay: 'transfer', store: 's1'),
      sale('2026-11-08', 10000, pay: 'Mixed', store: 's1'),
      sale('2026-11-04', 1000, pay: 'POS card', store: 's2'),
      sale('2026-11-02', 8000), // previous period
      sale('2026-10-30', 4000), // previous period
      sale('2026-10-01', 999), // outside both
      sale('2026-11-09', 7000, status: 'refunded'), // not counted
      sale('2026-11-09', 300, status: 'cancelled'),
    ];
    final d = ReportData.fromRows(rows, range, storeName: (id) => id == 's1' ? 'Main shop' : 'Annex');

    test('totals only completed sales in range', () {
      expect(d.total, 18500.5);
      expect(d.count, 4);
      expect(d.average, closeTo(4625.125, 1e-9));
    });

    test('daily is one figure per day, oldest first', () {
      expect(d.daily.length, 7);
      expect(d.daily.first, 1000); // 4 Nov
      expect(d.daily[4], 10000); // 8 Nov
      expect(d.daily.last, 7500.5); // 10 Nov
      expect(d.bestDayIndex, 4);
      expect(d.bestDay, DateTime(2026, 11, 8));
    });

    test('compares with the previous period', () {
      expect(d.previousTotal, 12000);
      expect(d.hasPrevious, true);
      expect(d.deltaPercent, closeTo(54.17, 0.01));
    });

    test('payments are normalised and sorted largest first', () {
      expect(d.payments.map((s) => s.label), ['Mixed', 'Cash', 'Transfer', 'Card']);
      expect(d.payments.first.amount, 10000);
    });

    test('stores use names, unassigned kept', () {
      expect(d.stores.map((s) => (s.label, s.amount)), [('Main shop', 12500.5), ('Unassigned', 5000), ('Annex', 1000)]);
    });
  });

  test('no baseline gives zero delta, not infinity', () {
    final d = ReportData.fromRows([sale('2026-11-10', 500)], ReportRange.of(ReportPeriod.today, now));
    expect(d.hasPrevious, false);
    expect(d.deltaPercent, 0);
  });

  test('empty rows', () {
    final d = ReportData.fromRows(const [], ReportRange.of(ReportPeriod.last7, now));
    expect((d.total, d.count, d.average, d.bestDay), (0, 0, 0, null));
    expect(d.daily, List.filled(7, 0.0));
  });

  test('top products from items, camelCase fields, by revenue', () {
    final d = ReportData.fromRows([
      sale('2026-11-10', 3000, items: [
        {'name': 'Rice', 'quantity': 2, 'unitPrice': 1000},
        {'name': 'Oil', 'quantity': 1, 'total': 1000},
      ]),
      sale('2026-11-09', 1500, items: [
        {'productName': 'Rice', 'qty': 1, 'price': 1500},
      ]),
    ], ReportRange.of(ReportPeriod.last7, now));
    expect(d.products.map((p) => (p.name, p.quantity, p.revenue)), [('Rice', 3.0, 3500.0), ('Oil', 1.0, 1000.0)]);
  });

  test('camelCase sale fields and unreadable dates', () {
    final d = ReportData.fromRows([
      {'createdAt': '2026-11-10T09:00:00', 'finalAmount': 700, 'paymentMethod': 'Transfer'},
      {'createdAt': 'garbage', 'final_amount': 900},
    ], ReportRange.of(ReportPeriod.today, now));
    expect((d.total, d.count), (700, 1));
  });
}
