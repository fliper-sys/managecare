import '../deposits/bank_deposit_math.dart';

/// Owners and admins may correct the cash totals; managers may not.
bool canCorrectCashTotals({required String role, required bool isOwner}) => isOwner || const ['owner', 'admin', 'sub_admin'].contains(role);

/// The summary fields an owner can correct, with their labels.
const cashTotalFields = <String, String>{
  'cash_income': 'Pump cash income',
  'pos_income': 'POS / transfer income',
  'total_bank_deposits': 'Bank deposits',
  'total_admin_submissions': 'Admin cash',
  'balance_cash_at_hand': 'Cash at hand',
};

/// Request body for a totals correction.
Map<String, dynamic> correctionBody({required Map<String, String> values, required String note, required String? userId, required String? userName}) => {
      for (final f in cashTotalFields.keys) f: depositNum(values[f]),
      'note': note.trim(),
      'corrected_by': userId,
      'corrected_by_name': userName,
    };

/// Why an admin cash submission cannot be saved yet, or null.
String? adminSubmissionBlocker({required String receiver, required double amount}) => receiver.trim().isEmpty || amount <= 0 ? 'Enter receiver and amount' : null;

/// Request body for cash given to an admin.
Map<String, dynamic> adminSubmissionBody({required String receiver, required double amount, required String note, required String? userId, required String? userName}) => {
      'receiver_name': receiver.trim(),
      'amount': amount,
      'note': note.trim(),
      'submitted_by': userId,
      'submitted_by_name': userName,
    };

String csvCell(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';

/// The cash report as CSV text: pump income, bank deposits, admin submissions.
String cashReportCsv({required List<Map<String, dynamic>> income, required List<Map<String, dynamic>> deposits, required List<Map<String, dynamic>> admin}) {
  final rows = <List<Object?>>[
    ['Type', 'Date', 'Name', 'Pump/Bank/Admin', 'Cash', 'POS', 'Total', 'Balance', 'Note'],
    for (final e in income) ['Pump Income', e['created_at'] ?? '', e['worker_name'] ?? '', e['pump_number'] ?? '', e['cash_amount'] ?? 0, e['pos_amount'] ?? 0, e['total_amount'] ?? 0, '', e['note'] ?? ''],
    for (final d in deposits)
      ['Bank Deposit', '${d['deposit_date'] ?? ''} ${d['deposit_time'] ?? ''}', d['depositor_name'] ?? '', d['bank_name'] ?? '', d['deposited_cash_entry'] ?? d['amount'] ?? 0, '', d['amount'] ?? 0, d['balance_cash_at_hand'] ?? 0, d['account_name'] ?? ''],
    for (final e in admin)
      ['Admin Submission', '${e['submission_date'] ?? ''} ${e['submission_time'] ?? ''}', e['submitted_by_name'] ?? '', e['receiver_name'] ?? '', e['amount'] ?? 0, '', e['amount'] ?? 0, e['balance_cash_at_hand'] ?? 0, e['note'] ?? ''],
  ];
  return rows.map((r) => r.map(csvCell).join(',')).join('\n');
}
