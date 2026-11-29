import '../../../services/managecare_api_client.dart';
import 'credit_math.dart';

/// What one customer may still buy on credit. Safe for any cashier to read.
class CreditStanding {
  const CreditStanding({required this.limit, required this.balance});
  final double limit;
  final double balance;
  double get room => creditRoom(limit: limit, balance: balance);
}

/// A customer row in the tracker.
class DebtorRow {
  const DebtorRow({required this.id, required this.name, required this.phone, required this.limit, required this.balance});
  final String id;
  final String name;
  final String? phone;
  final double limit;
  final double balance;
}

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Talks to routes/credit.js. The tracker calls are for owners and managers;
/// the server refuses anyone else.
class CreditRepository {
  CreditRepository(this.businessId, {ManagecareApiClient? api}) : _api = api ?? ManagecareApiClient.instance;
  final String businessId;
  final ManagecareApiClient _api;

  Map _map(dynamic r) => r is Map ? r : const {};

  Future<CreditStanding> standing(String customerId) async {
    final r = _map(await _api.get('/api/credit/$businessId/room/$customerId'));
    return CreditStanding(limit: _d(r['limit']), balance: _d(r['balance']));
  }

  Future<List<DebtorRow>> debtors() async {
    final r = _map(await _api.get('/api/credit/$businessId/customers'));
    final rows = r['data'] is List ? r['data'] as List : const [];
    return [
      for (final m in rows.whereType<Map>())
        DebtorRow(
          id: '${m['id']}',
          name: '${m['name'] ?? 'Customer'}',
          phone: m['phone']?.toString(),
          limit: _d(m['credit_limit']),
          balance: _d(m['balance']),
        ),
    ];
  }

  Future<({DebtorRow customer, List<LedgerEntry> ledger})> ledger(String customerId) async {
    final r = _map(await _api.get('/api/credit/$businessId/customers/$customerId'));
    final c = _map(r['customer']);
    final l = r['ledger'] is List ? r['ledger'] as List : const [];
    final entries = [for (final m in l.whereType<Map>()) LedgerEntry.fromMap(m)];
    final acc = CreditAccount.fromEntries(entries);
    return (
      customer: DebtorRow(id: customerId, name: '${c['name'] ?? 'Customer'}', phone: c['phone']?.toString(), limit: _d(c['credit_limit']), balance: acc.balance),
      ledger: entries,
    );
  }

  Future<void> pay(String customerId, double amount, {required String method, String? note, String? byName}) =>
      _api.post('/api/credit/$businessId/customers/$customerId/payments', body: {'amount': amount, 'method': method, 'note': note, 'by_name': byName});

  Future<void> writeOff(String customerId, double amount, {String? note, String? byName}) =>
      _api.post('/api/credit/$businessId/customers/$customerId/write-off', body: {'amount': amount, 'note': note, 'by_name': byName});

  Future<void> setLimit(String customerId, double limit) =>
      _api.put('/api/credit/$businessId/customers/$customerId/limit', body: {'credit_limit': limit});
}
