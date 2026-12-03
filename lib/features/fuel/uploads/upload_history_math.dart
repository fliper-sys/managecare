import '../upload/upload_math.dart';

double _d(Object? v) => uploadNum(v) ?? 0.0;

/// A pump a list can be filtered by.
class PumpOption {
  const PumpOption({required this.id, required this.number, required this.product});
  final String id;
  final String number;
  final String product;
  String get label => 'Pump $number${product.isEmpty ? '' : ' · $product'}';
}

/// Configured pumps plus any pump seen only in the uploads, numbered order.
List<PumpOption> pumpOptions({required List<Map<String, dynamic>> pumps, required List<Map<String, dynamic>> uploads}) {
  final out = <PumpOption>[];
  final seen = <String>{};
  void add(String id, String number, String product) {
    final n = number.trim();
    final key = id.trim().isNotEmpty ? id.trim() : (n.isNotEmpty ? 'number:$n' : '');
    if (key.isEmpty || !seen.add(key)) return;
    out.add(PumpOption(id: key, number: n, product: product.trim()));
  }

  for (final p in pumps) {
    add(p['id']?.toString() ?? '', p['pumpNumber']?.toString() ?? '', p['productName']?.toString() ?? 'Fuel');
  }
  for (final r in uploads) {
    add(r['pumpId']?.toString() ?? '', r['pumpNumber']?.toString() ?? '', r['productName']?.toString() ?? 'Fuel');
  }
  out.sort((a, b) {
    final x = double.tryParse(a.number), y = double.tryParse(b.number);
    return x != null && y != null ? x.compareTo(y) : a.number.compareTo(b.number);
  });
  return out;
}

/// Does [row] belong to the selected pump (null keeps everything)?
bool matchesPump(Map<String, dynamic> row, PumpOption? selected) {
  if (selected == null || selected.id.isEmpty) return true;
  final rowId = row['pumpId']?.toString().trim();
  final rowNumber = row['pumpNumber']?.toString().trim();
  if (selected.id.startsWith('number:')) return rowNumber == selected.id.substring(7).trim();
  if (rowId == selected.id.trim()) return true;
  return selected.number.isNotEmpty && rowNumber == selected.number;
}

/// Sold volume: stored, else cash-derived, else the meter difference.
double historySoldVolume(Map<String, dynamic> r) {
  final sold = _d(r['soldVolume']);
  if (sold > 0) return sold;
  final cashVol = _d(r['cashDerivedVolume']);
  if (cashVol > 0) return cashVol;
  return _d(r['closingVolume']) - _d(r['openingVolume']);
}

/// Expected amount: stored, else the shift cash rise, else volume x price.
double historyExpected(Map<String, dynamic> r, double sold) {
  final stored = _d(r['expectedAmount']);
  if (stored > 0) return stored;
  final diff = _d(r['shiftCloseCash']) - _d(r['shiftOpeningCash']);
  if (diff > 0) return double.parse(diff.toStringAsFixed(2));
  final price = _d(r['productPrice']);
  if (sold > 0 && price > 0) return double.parse((sold * price).toStringAsFixed(2));
  return 0.0;
}

double historyCash(Map<String, dynamic> r) => _d(r['todayPumpCash']) > 0 ? _d(r['todayPumpCash']) : _d(r['cashAmount']);

double historyTotalPaid(Map<String, dynamic> r) {
  final recorded = _d(r['totalPaid']);
  return recorded > 0 ? recorded : historyCash(r) + _d(r['posAmount']);
}

/// "₦500 x 4, ₦100 x 2" from a list or map breakdown.
String historyBreakdown(Object? raw) {
  final parts = <String>[];
  void add(Object? denom, Object? pieces) {
    final d = denom?.toString().trim() ?? '';
    final p = _d(pieces);
    if (d.isEmpty || p <= 0) return;
    parts.add('₦$d x ${p == p.roundToDouble() ? p.toInt() : p.toStringAsFixed(2)}');
  }

  if (raw is List) {
    for (final e in raw) {
      if (e is Map) add(e['denomination'], e['pieces'] ?? e['count']);
    }
  } else if (raw is Map) {
    for (final e in raw.entries) {
      final v = e.value;
      add(e.key, v is Map ? (v['pieces'] ?? v['count']) : v);
    }
  }
  return parts.join(', ');
}

String historyStatusLabel(String s) => switch (s) {
      'approved' => 'Approved',
      'declined' => 'Declined',
      'faulty' => 'Faulty',
      'resubmitted' => 'Resubmitted',
      _ => 'Pending review',
    };

/// 'success' | 'danger' | 'warning' so the screen picks the chip tone.
String historyStatusTone(String s) => switch (s) {
      'approved' => 'success',
      'declined' || 'faulty' => 'danger',
      _ => 'warning',
    };

bool hasMismatch(Map<String, dynamic> r) {
  final notes = (r['discrepancyNotes'] as List?)?.whereType<String>() ?? const <String>[];
  return ((r['discrepancySummary'] as String?) ?? '').isNotEmpty || notes.isNotEmpty;
}

/// Rows for the list: not disputed, matching the pump, newest first.
List<Map<String, dynamic>> visibleUploads(List<Map<String, dynamic>> rows, PumpOption? pump) {
  final out = [for (final r in rows) if (r['isDisputed'] != true && matchesPump(r, pump)) r];
  out.sort((a, b) => '${b['uploadedAt'] ?? ''}'.compareTo('${a['uploadedAt'] ?? ''}'));
  return out;
}

/// One line in the discrepancy sheet. [unit] is 'L' or '₦'.
class ValidationRow {
  const ValidationRow(this.label, this.value, this.unit);
  final String label;
  final double value;
  final String unit;
}

/// The same checks the old discrepancy sheet showed, in the same order.
List<ValidationRow> validationRows(Map<String, dynamic> r) {
  final opening = _d(r['openingVolume']);
  final closing = _d(r['closingVolume']);
  final prevClosing = uploadNum(r['previousClosingVolume']);
  final analogOpen = uploadNum(r['analogOpeningVolume']);
  final analogClose = _d(r['analogClosingVolume']);
  final prevAnalog = uploadNum(r['previousAnalogClosingVolume']);
  final prevCash = uploadNum(r['previousShiftClosingCash']);
  final shiftOpenRaw = r['shiftOpeningCash'];
  final shiftCloseRaw = r['shiftCloseCash'];
  final sold = _d(r['soldVolume']);
  final expected = historyExpected(r, sold);
  final paid = (_d(r['todayPumpCash']) > 0 ? _d(r['todayPumpCash']) : _d(r['cashAmount'])) + _d(r['posAmount']);
  final meter = closing - opening;
  final shiftDiff = _d(shiftCloseRaw) - _d(shiftOpenRaw);
  return [
    if (prevClosing != null) ValidationRow('Opening vs last closing volume', opening - prevClosing, 'L'),
    // Last shift's close minus this shift's opening, as the old screen did.
    if (prevCash != null && shiftOpenRaw != null) ValidationRow('Last close cash vs opening cash', prevCash - _d(shiftOpenRaw), '₦'),
    if (shiftOpenRaw != null && shiftCloseRaw != null) ValidationRow('Shift cash (close minus opening)', shiftDiff, '₦'),
    if (analogOpen != null && prevAnalog != null) ValidationRow('Analog opening vs last analog closing', analogOpen - prevAnalog, 'L'),
    ValidationRow('Expected amount vs total paid', expected - paid, '₦'),
    ValidationRow('Sold volume vs meter volume', sold - meter, 'L'),
    ValidationRow('Meter volume vs analog volume', meter - (analogClose - (analogOpen ?? 0)), 'L'),
    ValidationRow('Shift cash vs total paid', shiftDiff - paid, '₦'),
  ];
}
