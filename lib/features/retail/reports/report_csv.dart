import 'report_data.dart';

String _cell(Object? v) {
  final s = '${v ?? ''}';
  return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

String _row(List<Object?> cells) => cells.map(_cell).join(',');
String _money(double v) => v.toStringAsFixed(2);
String _date(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The Retail report as CSV for a spreadsheet. Amounts are plain numbers in
/// naira with two decimals, no symbol or separators, so sums work.
String reportCsv(ReportData d, {String businessName = ''}) {
  final out = <String>[];
  if (businessName.isNotEmpty) out.add(_row(['Business', businessName]));
  out.add(_row(['From', _date(d.range.start)]));
  out.add(_row(['To', _date(d.range.end)]));
  out.add(_row(['Total sales (NGN)', _money(d.total)]));
  out.add(_row(['Number of sales', d.count]));
  out.add(_row(['Average sale (NGN)', _money(d.average)]));
  out.add(_row(['Previous period total (NGN)', _money(d.previousTotal)]));
  out.add('');
  out.add(_row(['Date', 'Sales (NGN)']));
  for (var i = 0; i < d.daily.length; i++) {
    final day = DateTime(d.range.start.year, d.range.start.month, d.range.start.day + i);
    out.add(_row([_date(day), _money(d.daily[i])]));
  }
  out.add('');
  out.add(_row(['Payment method', 'Sales (NGN)', 'Number of sales']));
  for (final p in d.payments) {
    out.add(_row([p.label, _money(p.amount), p.count]));
  }
  out.add('');
  out.add(_row(['Store', 'Sales (NGN)', 'Number of sales']));
  for (final s in d.stores) {
    out.add(_row([s.label, _money(s.amount), s.count]));
  }
  out.add('');
  out.add(_row(['Product', 'Quantity sold', 'Revenue (NGN)']));
  for (final p in d.products) {
    out.add(_row([p.name, p.quantity % 1 == 0 ? p.quantity.toInt() : p.quantity, _money(p.revenue)]));
  }
  return '${out.join('\r\n')}\r\n';
}
