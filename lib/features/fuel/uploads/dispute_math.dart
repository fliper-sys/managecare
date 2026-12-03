import '../upload/upload_math.dart';

/// Figures a manager may correct on a disputed upload, with the column the
/// `/adjust` endpoint takes and the label shown.
class AdjustField {
  const AdjustField(this.key, this.column, this.label);
  final String key;
  final String column;
  final String label;
}

const adjustFields = <AdjustField>[
  AdjustField('shiftOpeningCash', 'shift_opening_cash', 'Shift opening cash'),
  AdjustField('shiftCloseCash', 'shift_close_cash', 'Shift closing cash'),
  AdjustField('openingVolume', 'opening_volume', 'Opening volume (digital)'),
  AdjustField('closingVolume', 'closing_volume', 'Closing volume (digital)'),
  AdjustField('analogOpeningVolume', 'analog_opening_volume', 'Analog opening volume'),
  AdjustField('analogClosingVolume', 'analog_closing_volume', 'Analog closing volume'),
  AdjustField('soldVolume', 'sold_volume', 'Calculated sales volume (L)'),
  AdjustField('cashAmount', 'cash_amount', 'Total cash amount'),
  AdjustField('posAmount', 'pos_amount', 'Transfer / POS amount'),
];

/// Columns whose value actually changed. A blank or unreadable entry keeps
/// the old value, so only real edits are sent.
Map<String, double> adjustUpdates(Map<String, dynamic> row, Map<String, String> typed) {
  final out = <String, double>{};
  for (final f in adjustFields) {
    final old = uploadNum(row[f.key]) ?? 0.0;
    final text = typed[f.key]?.trim() ?? '';
    final value = text.isEmpty ? old : (uploadNum(text) ?? old);
    if (value != old) out[f.column] = value;
  }
  return out;
}

String adjustFieldLabel(String field) {
  for (final f in adjustFields) {
    if (f.column == field || f.key == field) return f.label;
  }
  return field;
}

String adjustActionLabel(String action) => switch (action) {
      'disputed' => 'Marked as disputed',
      'resolved' => 'Resolved',
      'adjusted' => 'Figures adjusted',
      _ => action,
    };

String adjustResultMessage({required bool resolve, required bool changed}) => resolve ? 'Dispute resolved. Upload returned to history' : (changed ? 'Adjustment saved' : 'No changes made');
