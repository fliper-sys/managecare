import 'package:flutter/foundation.dart';

/// Units sold whole: a cylinder is never split.
bool isWholeUnit(String unit) {
  final u = unit.trim().toLowerCase();
  return u == 'cyl' || u == 'cylinder';
}

/// Categories that count as fuel for the pump sale picker.
bool isPumpCategory(String category) {
  switch (category.trim().toLowerCase()) {
    case 'fuel':
    case 'petrol':
    case 'petroleum':
    case 'diesel':
    case 'kerosene':
    case 'gas':
      return true;
  }
  return false;
}

@immutable
class PumpQuote {
  const PumpQuote({required this.quantity, required this.amount});
  final double quantity;
  final double amount;
  bool get isValid => quantity > 0 && amount > 0;
}

/// What a customer gets and pays. By amount: litres follow from the money, and
/// whole units round down so the charge matches what is handed over. By
/// volume: the cost follows from the quantity.
PumpQuote quotePumpSale({required double price, required String unit, required bool byAmount, required double entered}) {
  if (price <= 0 || entered <= 0) return const PumpQuote(quantity: 0, amount: 0);
  final whole = isWholeUnit(unit);
  if (byAmount) {
    var qty = entered / price;
    if (whole) qty = qty.floorToDouble();
    return PumpQuote(quantity: qty, amount: qty * price);
  }
  final qty = whole ? entered.truncateToDouble() : entered;
  return PumpQuote(quantity: qty, amount: qty * price);
}

/// Quantity text: whole units with no decimals, fuel to three.
String pumpQuantityText(double qty, String unit) => '${qty.toStringAsFixed(isWholeUnit(unit) ? 0 : 3)} $unit'.trim();

/// Why the sale cannot be recorded yet, or null when it can.
String? pumpSaleBlocker({required PumpQuote quote, required bool isPumpOperator, required String? pumpId}) {
  if (!quote.isValid) return 'Enter a valid amount or volume';
  if (isPumpOperator && (pumpId == null || pumpId.isEmpty)) return 'Select an assigned pump before recording this sale';
  return null;
}

/// First letter up, the rest as given: "cash" becomes "Cash".
String paymentLabel(String raw) => raw.isEmpty ? 'Cash' : raw[0].toUpperCase() + raw.substring(1);
