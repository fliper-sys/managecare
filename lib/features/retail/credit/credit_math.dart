/// Pure credit maths for the Retail credit tracker. Mirrors the server:
/// balance = charges - payments - write-offs (routes/credit.js).
enum LedgerType { charge, payment, writeOff }

LedgerType _type(String? s) => switch (s) {
      'payment' => LedgerType.payment,
      'write_off' => LedgerType.writeOff,
      _ => LedgerType.charge,
    };

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.type,
    required this.amount,
    required this.at,
    this.saleId,
    this.dueDate,
    this.method,
    this.note,
    this.by,
  });

  final String id;
  final LedgerType type;
  final double amount;
  final DateTime at;
  final String? saleId;
  final DateTime? dueDate;
  final String? method;
  final String? note;
  final String? by;

  factory LedgerEntry.fromMap(Map m) => LedgerEntry(
        id: '${m['id']}',
        type: _type(m['entry_type']?.toString()),
        amount: _d(m['amount']),
        at: DateTime.tryParse('${m['created_at']}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
        saleId: m['sale_id']?.toString(),
        dueDate: m['due_date'] == null ? null : DateTime.tryParse('${m['due_date']}'),
        method: m['method']?.toString(),
        note: m['note']?.toString(),
        by: m['created_by_name']?.toString(),
      );
}

/// One credit sale and how much of it is still unpaid.
class OpenCharge {
  OpenCharge(this.entry, this.remaining);
  final LedgerEntry entry;
  double remaining;

  /// The date the money is expected: the due date if set, else the sale day.
  DateTime get dueOn => entry.dueDate ?? DateTime(entry.at.year, entry.at.month, entry.at.day);
}

enum AgeBucket { current, d1to30, d31to60, over60 }

extension AgeBucketLabel on AgeBucket {
  String get label => switch (this) {
        AgeBucket.current => 'Not due',
        AgeBucket.d1to30 => '1-30 days late',
        AgeBucket.d31to60 => '31-60 days late',
        AgeBucket.over60 => 'Over 60 days late',
      };
}

/// Days past due. Zero or less means not yet due.
int daysOverdue(DateTime dueOn, DateTime now) {
  final a = DateTime(dueOn.year, dueOn.month, dueOn.day);
  final b = DateTime(now.year, now.month, now.day);
  return b.difference(a).inDays;
}

AgeBucket bucketFor(int days) {
  if (days <= 0) return AgeBucket.current;
  if (days <= 30) return AgeBucket.d1to30;
  if (days <= 60) return AgeBucket.d31to60;
  return AgeBucket.over60;
}

class CreditAccount {
  CreditAccount._(this.entries, this.balance, this.open);

  final List<LedgerEntry> entries;
  final double balance;

  /// Unpaid charges, oldest first. Payments and write-offs are applied to the
  /// oldest charge first.
  final List<OpenCharge> open;

  factory CreditAccount.fromEntries(Iterable<LedgerEntry> all) {
    final entries = [...all]..sort((a, b) => a.at.compareTo(b.at));
    final open = <OpenCharge>[];
    var credit = 0.0; // money received before a charge existed (not expected)
    for (final e in entries) {
      if (e.type == LedgerType.charge) {
        open.add(OpenCharge(e, e.amount));
      } else {
        var left = e.amount;
        for (final c in open) {
          if (left <= 0) break;
          final take = left < c.remaining ? left : c.remaining;
          c.remaining -= take;
          left -= take;
        }
        credit += left;
      }
    }
    open.removeWhere((c) => c.remaining < 0.005);
    final bal = open.fold<double>(0, (a, c) => a + c.remaining) - credit;
    return CreditAccount._(entries, bal < 0.005 ? 0 : bal, open);
  }

  double overdue(DateTime now) =>
      open.where((c) => daysOverdue(c.dueOn, now) > 0).fold(0.0, (a, c) => a + c.remaining);

  Map<AgeBucket, double> ageing(DateTime now) {
    final out = {for (final b in AgeBucket.values) b: 0.0};
    for (final c in open) {
      final b = bucketFor(daysOverdue(c.dueOn, now));
      out[b] = out[b]! + c.remaining;
    }
    return out;
  }
}

/// What a till can still sell on credit to one customer.
double creditRoom({required double limit, required double balance}) {
  final r = limit - balance;
  return r < 0 ? 0 : r;
}

/// Why a credit sale cannot go ahead, or null when it can.
String? creditProblem({required bool hasCustomer, required double amount, required double room, required double limit}) {
  if (amount <= 0) return null;
  if (!hasCustomer) return 'Pick a customer to sell on credit.';
  if (limit <= 0) return 'This customer has no credit limit. A manager can set one.';
  if (amount > room + 0.005) return 'Over the credit limit by the amount above the room left.';
  return null;
}

/// Splits a credit sale: the part paid now and the part owed.
({double paidNow, double onCredit}) creditSplit({required double total, required double deposit}) {
  final d = deposit.clamp(0, total).toDouble();
  return (paidNow: d, onCredit: total - d);
}

/// Why a repayment or write-off cannot be saved, or null.
String? repaymentProblem({required double amount, required double owed}) {
  if (amount <= 0) return 'Enter an amount.';
  if (amount > owed + 0.005) return 'More than the customer owes.';
  return null;
}
