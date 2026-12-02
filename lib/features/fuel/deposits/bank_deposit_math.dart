import 'package:flutter/foundation.dart';

double depositNum(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.replaceAll(',', '').trim()) ?? 0;

const _cashRoles = ['owner', 'admin', 'sub_admin', 'manager', 'fuel_manager'];

/// Bank deposits and cash tracking are for owners and managers only.
bool canUseStationCash({required String role, required bool isOwner}) => isOwner || _cashRoles.contains(role);

String _two(int n) => n.toString().padLeft(2, '0');

/// "2026-12-02".
String depositDateText(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// "09:05".
String depositTimeText(int hour, int minute) => '${_two(hour)}:${_two(minute)}';

/// Why a deposit cannot be saved yet, or null.
String? depositBlocker({required String depositor, required String bank, required double amount}) {
  if (depositor.trim().isEmpty || bank.trim().isEmpty || amount <= 0) return 'Enter depositor, deposited cash and bank';
  return null;
}

/// The request body for a new deposit.
Map<String, dynamic> depositBody({
  required String depositor,
  required DateTime date,
  required int hour,
  required int minute,
  required double amount,
  required String bank,
  required String accountNumber,
  required String accountName,
  required String? receiptUrl,
  required String? recordedBy,
  required String? recordedByName,
}) =>
    {
      'depositor_name': depositor.trim(),
      'deposit_date': depositDateText(date),
      'deposit_time': depositTimeText(hour, minute),
      'amount': amount,
      'deposited_cash_entry': amount,
      'bank_name': bank.trim(),
      'account_number': accountNumber.trim(),
      'account_name': accountName.trim(),
      'receipt_url': receiptUrl,
      'recorded_by': recordedBy,
      'recorded_by_name': recordedByName,
    };

@immutable
class DepositLine {
  const DepositLine({required this.amount, required this.bank, required this.depositor, required this.when, required this.balance, required this.receiptUrl});
  final double amount, balance;
  final String bank, depositor, when, receiptUrl;
  bool get hasReceipt => receiptUrl.isNotEmpty;
}

DepositLine depositLine(Map<String, dynamic> r) => DepositLine(
      amount: depositNum(r['amount']),
      bank: '${r['bank_name'] ?? ''}',
      depositor: '${r['depositor_name'] ?? ''}',
      when: '${r['deposit_date'] ?? ''} ${r['deposit_time'] ?? ''}'.trim(),
      balance: depositNum(r['balance_cash_at_hand']),
      receiptUrl: '${r['receipt_url'] ?? ''}',
    );

/// Sum of every deposit shown.
double depositsTotal(Iterable<DepositLine> lines) => lines.fold(0.0, (s, l) => s + l.amount);
