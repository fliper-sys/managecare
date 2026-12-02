import 'package:flutter/foundation.dart';

double reviewNum(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '').trim()) ?? 0;

/// The editable reading fields on a pump upload, in screen order.
const reviewFields = <String, String>{
  'opening_volume': 'Opening volume',
  'closing_volume': 'Closing volume',
  'analog_opening_volume': 'Analog opening volume',
  'analog_closing_volume': 'Analog closing volume',
  'sold_volume': 'Sold volume',
  'shift_opening_cash': 'Shift opening cash',
  'shift_close_cash': 'Shift closing cash',
  'cash_amount': 'Cash amount',
  'pos_amount': 'POS / transfer amount',
};

/// Volume implied by the cash taken over the shift. Falls back to what the
/// operator reported when the product has no price.
Object? reviewSoldVolume(Map<String, dynamic> u) {
  final price = reviewNum(u['productPrice']);
  if (price <= 0) return u['soldVolume'];
  final v = (reviewNum(u['shiftCloseCash']) - reviewNum(u['shiftOpeningCash'])) / price;
  return v < 0 ? 0.0 : v;
}

/// Starting values for the editable fields.
Map<String, double> reviewStartValues(Map<String, dynamic> u) {
  final src = <String, dynamic>{
    'opening_volume': u['openingVolume'],
    'closing_volume': u['closingVolume'],
    'analog_opening_volume': u['analogOpeningVolume'],
    'analog_closing_volume': u['analogClosingVolume'],
    'sold_volume': reviewSoldVolume(u),
    'shift_opening_cash': u['shiftOpeningCash'],
    'shift_close_cash': u['shiftCloseCash'],
    'cash_amount': u['cashAmount'],
    'pos_amount': u['posAmount'],
  };
  return {for (final k in reviewFields.keys) k: reviewNum(src[k])};
}

@immutable
class CashLine {
  const CashLine({required this.denomination, required this.pieces});
  final double denomination;
  final int pieces;
  double get amount => denomination * pieces;
}

/// Denomination lines from the upload. Lines without a denomination are dropped.
List<CashLine> cashLinesFrom(Object? raw) => [
      for (final e in (raw as List?)?.whereType<Map>() ?? const <Map>[])
        if (reviewNum(e['denomination']) > 0) CashLine(denomination: reviewNum(e['denomination']), pieces: int.tryParse('${e['pieces'] ?? 0}') ?? 0)
    ];

double cashLinesTotal(Iterable<CashLine> lines) => lines.fold(0.0, (s, l) => s + l.amount);

/// The `updates` body sent when a manager approves.
Map<String, dynamic> approvalUpdates({required Map<String, double> values, required List<CashLine> lines}) => {
      ...values,
      'cash_breakdown': [
        for (final l in lines) {'denomination': l.denomination, 'pieces': l.pieces, 'amount': l.amount}
      ],
    };

/// Plain wording for a review result.
String reviewResultText(String action) => action == 'approve' ? 'Pump upload approved' : 'Pump upload marked $action';

/// One line of the review log: "Field: old -> new".
String adjustmentLine(Map change) => '${change['field']}: ${change['oldValue']} -> ${change['newValue']}';
