/// Pure helpers for the sub admin daily WhatsApp section.

const subAdminRoleKey = 'sub_admin';

bool isSubAdmin(Map<String, dynamic>? worker) =>
    (worker?['roleKey'] ?? worker?['role_key'] ?? '').toString().toLowerCase() == subAdminRoleKey;

/// Digits only, Nigerian numbers starting 0 become 234…; '' when unusable.
String waPhone(String raw) {
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = '234${d.substring(1)}';
  if (d.length == 10) d = '234$d';
  return d.length >= 11 ? d : '';
}

Uri waLink(String phone, String message) {
  final p = waPhone(phone);
  return Uri.parse('https://api.whatsapp.com/send?phone=$p&text=${Uri.encodeComponent(message)}');
}

List<Map<String, dynamic>> filterBusinesses(List<Map<String, dynamic>> all, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return all.where((b) {
    final hay = '${b['name'] ?? ''} ${b['business_type'] ?? b['businessType'] ?? ''} ${b['phone'] ?? ''}'.toLowerCase();
    return hay.contains(q);
  }).toList();
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', '')) ?? 0;

String dateLabel(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// The daily sales text sent to an owner, built from the daily-sales payload.
String dailyMessage({required String businessName, required DateTime date, required Map<String, dynamic> data}) {
  final total = _num(data['totalSales']);
  final prev = _num(data['previousDayTotal']);
  final b = StringBuffer()
    ..writeln('Daily Sales Summary for $businessName')
    ..writeln('Date: ${dateLabel(date)}')
    ..writeln('Total Sales: ₦${total.toStringAsFixed(2)}')
    ..writeln('Gross Profit: ₦${_num(data['grossProfit']).toStringAsFixed(2)} (Margin: ${_num(data['grossMarginPercent']).toStringAsFixed(1)}%)')
    ..writeln('Transactions: ${data['transactionCount'] ?? 0}');
  if (prev == 0) {
    b.writeln('Growth: N/A (no sales yesterday)');
  } else {
    final pct = (total - prev) / prev * 100;
    b.writeln('Growth: ${pct >= 0 ? '▲' : '▼'} ${pct.abs().toStringAsFixed(1)}% vs yesterday (₦${prev.toStringAsFixed(2)})');
  }
  final items = ((data['items'] as Map?) ?? {}).entries.map((e) {
    final v = (e.value as Map?) ?? {};
    return (name: e.key.toString(), qty: _num(v['quantity']), sales: _num(v['sales']));
  }).toList()
    ..sort((a, c) => c.sales.compareTo(a.sales));
  if (items.isNotEmpty) {
    b.writeln('\nTop Items:');
    for (var i = 0; i < items.length && i < 5; i++) {
      b.writeln('${i + 1}. ${items[i].name} x ${items[i].qty} - ₦${items[i].sales.toStringAsFixed(2)}');
    }
  }
  final cashiers = ((data['cashierTotals'] as Map?) ?? {}).entries.map((e) => (name: e.key.toString(), v: _num(e.value))).toList()
    ..sort((a, c) => c.v.compareTo(a.v));
  if (cashiers.isNotEmpty) {
    b.writeln('\nTop Cashiers:');
    for (var i = 0; i < cashiers.length && i < 5; i++) {
      b.writeln('${i + 1}. ${cashiers[i].name} - ₦${cashiers[i].v.toStringAsFixed(2)}');
    }
  }
  final methods = ((data['paymentMethodTotals'] as Map?) ?? {}).entries.map((e) => (name: e.key.toString(), v: _num(e.value))).toList()
    ..sort((a, c) => c.v.compareTo(a.v));
  if (methods.isNotEmpty && total > 0) {
    b.writeln('\nPayment Method Breakdown:');
    for (final m in methods) {
      b.writeln('- ${m.name}: ₦${m.v.toStringAsFixed(2)} (${(m.v / total * 100).toStringAsFixed(1)}%)');
    }
  }
  return b.toString().trimRight();
}

/// Webhook for the daily report, top level first then settings.
String? dailyWebhook(Map<String, dynamic> business) {
  final top = business['dailyReportWebhook'];
  if (top is String && top.trim().isNotEmpty) return top.trim();
  final s = business['settings'];
  if (s is Map && s['dailyReportWebhook'] is String && (s['dailyReportWebhook'] as String).trim().isNotEmpty) {
    return (s['dailyReportWebhook'] as String).trim();
  }
  return null;
}
