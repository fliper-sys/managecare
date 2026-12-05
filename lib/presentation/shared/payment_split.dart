/// Pure rules for the payment sheet's split option.
library;

double parseAmount(String text) => double.tryParse(text.trim().replaceAll(',', '')) ?? 0.0;

/// A split is valid when it adds up to the amount within one kobo (0.01),
/// or when there is no amount to match.
bool splitMatches(double total, double? amount) => amount == null || (total - amount).abs() <= 0.01;

/// What is still to be allocated (negative when over).
double splitRemaining(double total, double amount) => amount - total;

/// The string the sheet returns for a split payment.
String splitLabel(double cash, double card, double transfer) => 'Multiple (Cash: ${cash.toStringAsFixed(2)}, Card: ${card.toStringAsFixed(2)}, Transfer: ${transfer.toStringAsFixed(2)})';
