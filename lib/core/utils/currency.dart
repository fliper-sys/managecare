import 'package:intl/intl.dart';

/// Simple currency formatter for NGN displays across the app.
const String kNairaSymbol = '₦';
const String kNairaFallbackSymbol = 'NGN ';

String formatCurrency(
  double amount, {
  String symbol = kNairaSymbol,
  int decimalDigits = 2,
}) {
  try {
    final f = NumberFormat.currency(
      locale: 'en_NG',
      symbol: symbol,
      decimalDigits: decimalDigits,
    );
    return f.format(amount);
  } catch (_) {
    return '$symbol${amount.toStringAsFixed(decimalDigits)}';
  }
}

/// Short form for tight dashboard cards: ₦950, ₦8.8k, ₦1.2M. Uses the same
/// ₦ symbol as [formatCurrency] so cards and receipts agree.
String formatCurrencyCompact(double amount, {String symbol = kNairaSymbol}) {
  final abs = amount.abs();
  final sign = amount < 0 ? '-' : '';
  String trim(double v) {
    final t = v.toStringAsFixed(1);
    return t.endsWith('.0') ? t.substring(0, t.length - 2) : t;
  }

  if (abs >= 1000000000) return '$sign$symbol${trim(abs / 1000000000)}B';
  if (abs >= 1000000) return '$sign$symbol${trim(abs / 1000000)}M';
  if (abs >= 1000) return '$sign$symbol${trim(abs / 1000)}k';
  return '$sign$symbol${abs.toStringAsFixed(0)}';
}

/// Formats a stock quantity without a trailing ".0" (11.0 -> "11", 2.5 -> "2.5").
String formatQuantity(num value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');
}
