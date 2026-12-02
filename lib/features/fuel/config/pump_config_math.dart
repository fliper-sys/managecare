/// Category test used when choosing what a pump dispenses.
bool isDispensableCategory(String category) {
  final c = category.toLowerCase();
  return c.contains('fuel') || c.contains('petroleum') || c.contains('petrol') || c.contains('diesel') || c.contains('kerosene') || c.contains('gas');
}

/// The next free pump number: one more than the highest numeric one.
String nextPumpNumber(Iterable<Map<String, dynamic>> pumps) {
  var max = 0;
  for (final p in pumps) {
    final n = int.tryParse('${p['pumpNumber'] ?? ''}'.trim());
    if (n != null && n > max) max = n;
  }
  return '${max + 1}';
}

/// Why a pump cannot be saved yet, or null.
String? pumpBlocker({required String number, required String? productId}) {
  if (number.trim().isEmpty) return 'Enter a pump number';
  if (productId == null || productId.isEmpty) return 'No dispensing product selected. Add a Fuel-category inventory item first, then try again.';
  return null;
}

/// True when another pump already uses this number.
bool pumpNumberTaken(String number, Iterable<Map<String, dynamic>> pumps, {String? exceptId}) {
  final n = number.trim().toLowerCase();
  return pumps.any((p) => '${p['id']}' != exceptId && '${p['pumpNumber'] ?? ''}'.trim().toLowerCase() == n);
}

/// Request body for creating or editing a pump.
Map<String, dynamic> pumpPayload({
  required String? id,
  required String number,
  required String productId,
  required String productName,
  required String productUnit,
  required double productPrice,
  required String model,
  required String serial,
  required String manufacturer,
  required String year,
}) =>
    {
      'id': id,
      'pump_number': number.trim(),
      'product_id': productId,
      'product_name': productName,
      'product_unit': productUnit,
      'product_price': productPrice,
      'model': model.trim(),
      'serial_number': serial.trim(),
      'manufacturer': manufacturer.trim(),
      'manufacture_year': year.trim(),
    };

/// "Premium Motor Spirit · Dantata 3000", skipping empty parts.
String pumpSubtitle(Map<String, dynamic> p) {
  final make = ['${p['manufacturer'] ?? ''}'.trim(), '${p['model'] ?? ''}'.trim()].where((e) => e.isNotEmpty).join(' ');
  return ['${p['productName'] ?? 'Fuel'}', if (make.isNotEmpty) make].join(' · ');
}
