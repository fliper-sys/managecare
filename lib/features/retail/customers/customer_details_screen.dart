import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart';
import '../../../data/local/database_helper.dart';
import '../../../data/models/customer_model.dart';
import '../../../data/repositories/customer_repository_impl.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../presentation/customers/screens/customer_details_screen.dart'
    show EditCustomerScreen;
import '../../../providers/business_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../shared_features/active_profile.dart';

/// V2 customer profile for retail and bakery. Data mutations continue through
/// the existing repository and customer providers.
class RetailCustomerDetailsScreen extends StatefulWidget {
  const RetailCustomerDetailsScreen({super.key, required this.customerId});

  final String customerId;

  @override
  State<RetailCustomerDetailsScreen> createState() =>
      _RetailCustomerDetailsScreenState();
}

class _RetailCustomerDetailsScreenState
    extends State<RetailCustomerDetailsScreen> {
  late final CustomerRepositoryImpl _repository =
      CustomerRepositoryImpl(firestore: FirebaseFirestore.instance);
  Map<String, dynamic>? _customer;
  List<Map<String, dynamic>> _history = const [];
  bool _loading = true;
  bool _historyLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCustomer();
  }

  Future<void> _loadCustomer() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    Map<String, dynamic>? local;
    try {
      try {
        final rows = await DatabaseHelper.instance.query(
          'customers',
          where: 'id = ?',
          whereArgs: [widget.customerId],
          limit: 1,
        );
        if (rows.isNotEmpty) local = Map<String, dynamic>.from(rows.first);
      } catch (_) {
        // Local storage may not be initialized on web.
      }
      final remote = await _repository.getCustomerById(widget.customerId);
      if (remote == null && local == null) {
        if (!mounted) return;
        setState(() {
          _error = 'Customer not found';
          _loading = false;
        });
        return;
      }
      if (!mounted) return;
      setState(() {
        _customer = Map<String, dynamic>.from(remote ?? local!);
        _loading = false;
      });
      await _loadHistory();
    } catch (_) {
      if (!mounted) return;
      if (local != null) {
        setState(() {
          _customer = local;
          _loading = false;
        });
        await _loadHistory();
      } else {
        setState(() {
          _error =
              'Could not load this customer. Check your connection and retry.';
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadHistory() async {
    final businessId = context.read<BusinessProvider>().currentBusiness?.id ??
        _customer?['businessId']?.toString() ??
        '';
    if (businessId.isEmpty) {
      if (mounted) setState(() => _history = const []);
      return;
    }
    if (mounted) setState(() => _historyLoading = true);
    try {
      final provider = context.read<CustomerProvider>();
      provider.setBusinessId(businessId);
      final rows = await provider.getCustomerPurchaseHistory(widget.customerId);
      if (!mounted) return;
      setState(() => _history =
          rows.map((row) => Map<String, dynamic>.from(row)).toList());
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Future<void> _edit() async {
    final customer = _customer;
    if (customer == null) return;
    final businessId = context.read<BusinessProvider>().currentBusiness?.id ??
        customer['businessId']?.toString() ??
        '';
    if (businessId.isEmpty) {
      notify(context, 'Could not edit customer',
          subtitle: 'No business is selected.', tone: IslandTone.warn);
      return;
    }
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => EditCustomerScreen(
          customerId: widget.customerId,
          businessId: businessId,
          initialCustomer: Map<String, dynamic>.from(customer),
        ),
      ),
    );
    if (updated == null || !mounted) return;
    setState(() => _customer = updated);
    await _loadHistory();
    final provider = context.read<CustomerProvider>();
    provider.setBusinessId(businessId);
    await provider.loadCustomers();
  }

  Future<void> _delete() async {
    final customer = _customer;
    if (customer == null) return;
    final name = _name(customer);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete customer?'),
        content: Text('Delete $name? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repository.deleteCustomer(widget.customerId);
      if (!mounted) return;
      notify(context, 'Customer deleted', subtitle: name);
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        notify(context, 'Could not delete customer',
            subtitle: '$error', tone: IslandTone.warn);
      }
    }
  }

  Future<void> _startSale() async {
    final customer = _customer;
    if (customer == null) return;
    final businessId = context.read<BusinessProvider>().currentBusiness?.id ??
        customer['businessId']?.toString() ??
        '';
    final provider = context.read<CustomerProvider>();
    if (businessId.isNotEmpty) provider.setBusinessId(businessId);
    provider.selectCustomer(
      CustomerModel.fromJson(customer, documentId: widget.customerId),
    );
    if (mounted) Navigator.of(context).pushNamed(Routes.retailPos);
  }

  String _name(Map<String, dynamic> customer) =>
      (customer['fullName'] ?? customer['name'] ?? 'Customer').toString();

  DateTime? _date(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  double _amount(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: Text('Customer',
                      style: AppType.sans(
                          size: 20, weight: FontWeight.w800, color: t.ink)),
                ),
                ManageIconButton(
                  tooltip: 'Refresh',
                  icon: Icon(Icons.refresh_rounded, color: t.ink),
                  onPressed: _loading ? null : _loadCustomer,
                ),
                ManageIconButton(
                  tooltip: 'Edit customer',
                  icon: Icon(Icons.edit_outlined, color: t.ink),
                  onPressed: _customer == null ? null : _edit,
                ),
                ManageIconButton(
                  tooltip: 'Delete customer',
                  icon: Icon(Icons.delete_outline_rounded, color: t.danger),
                  onPressed: _customer == null ? null : _delete,
                ),
              ]),
            ),
            Expanded(child: _body(t, accent)),
          ]),
        ),
      ),
    );
  }

  Widget _body(AppTokens t, Color accent) {
    if (_loading) {
      return ListView(
        padding: const EdgeInsets.all(AppTokens.s16),
        children: const [
          SkeletonBlock(height: 130),
          SizedBox(height: AppTokens.s12),
          SkeletonBlock(height: 90),
          SizedBox(height: AppTokens.s12),
          SkeletonBlock(height: 180),
        ],
      );
    }
    if (_error != null || _customer == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error ?? 'Customer not found',
                textAlign: TextAlign.center,
                style: AppType.sans(size: 14, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s12),
            ManageChip(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              on: true,
              accent: accent,
              onTap: _loadCustomer,
            ),
          ]),
        ),
      );
    }

    final customer = _customer!;
    final name = _name(customer);
    final phone =
        (customer['phoneNumber'] ?? customer['phone'] ?? '').toString();
    final email = (customer['email'] ?? '').toString();
    final address = (customer['address'] ?? '').toString();
    final orders =
        customer['totalOrders'] ?? customer['totalTransactions'] ?? 0;
    final spent = _amount(customer['totalPurchases'] ?? customer['totalSpent']);
    final created = _date(customer['createdAt']);
    final points = customer['loyaltyPoints'] ?? 0;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();

    return RefreshIndicator(
      onRefresh: _loadCustomer,
      color: accent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
            AppTokens.s16, AppTokens.s12, AppTokens.s16, AppTokens.s32),
        children: [
          ManageCard(
            padding: const EdgeInsets.all(AppTokens.s16),
            child: Row(children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppTokens.tint(accent, amount: .16),
                child: Text(initials.isEmpty ? 'C' : initials,
                    style: AppType.sans(
                        size: 18, weight: FontWeight.w800, color: accent)),
              ),
              const SizedBox(width: AppTokens.s12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.sans(
                              size: 19, weight: FontWeight.w800, color: t.ink)),
                      const SizedBox(height: AppTokens.s4),
                      Text(
                          created == null
                              ? 'Customer profile'
                              : 'Customer since ${DateFormat('d MMM yyyy').format(created)}',
                          style: AppType.sans(size: 12, color: t.inkMuted)),
                    ]),
              ),
            ]),
          ),
          const SizedBox(height: AppTokens.s12),
          Row(children: [
            Expanded(
                child: _stat(t, accent, 'Orders', '$orders',
                    Icons.shopping_bag_outlined)),
            const SizedBox(width: AppTokens.s8),
            Expanded(
                child: _stat(t, accent, 'Total spent',
                    formatNairaPrecise(spent), Icons.trending_up_rounded)),
            const SizedBox(width: AppTokens.s8),
            Expanded(
                child: _stat(
                    t, accent, 'Points', '$points', Icons.stars_outlined)),
          ]),
          const SizedBox(height: AppTokens.s16),
          Text('Contact information',
              style: AppType.sans(
                  size: 16, weight: FontWeight.w800, color: t.ink)),
          const SizedBox(height: AppTokens.s8),
          ManageCard(
            padding: const EdgeInsets.all(AppTokens.s16),
            child: Column(children: [
              _contactRow(t, Icons.phone_outlined, 'Phone', phone),
              const Divider(height: AppTokens.s16),
              _contactRow(t, Icons.mail_outline_rounded, 'Email', email),
              const Divider(height: AppTokens.s16),
              _contactRow(t, Icons.location_on_outlined, 'Address', address),
            ]),
          ),
          const SizedBox(height: AppTokens.s12),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: _startSale,
              icon: const Icon(Icons.point_of_sale_rounded),
              label: const Text('Start sale for customer'),
            ),
          ),
          const SizedBox(height: AppTokens.s16),
          Row(children: [
            Expanded(
                child: Text('Purchase history',
                    style: AppType.sans(
                        size: 16, weight: FontWeight.w800, color: t.ink))),
            ManageIconButton(
              tooltip: 'Refresh purchase history',
              icon: Icon(Icons.refresh_rounded, color: t.ink),
              onPressed: _historyLoading ? null : _loadHistory,
            ),
          ]),
          const SizedBox(height: AppTokens.s8),
          if (_historyLoading && _history.isEmpty)
            const SkeletonBlock(height: 132)
          else if (_history.isEmpty)
            ManageCard(
              padding: const EdgeInsets.all(AppTokens.s16),
              child: Text('No purchase history yet for this customer.',
                  style: AppType.sans(size: 13, color: t.inkMuted)),
            )
          else
            ..._history.map((sale) => Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.s8),
                  child: _purchaseCard(t, sale),
                )),
        ],
      ),
    );
  }

  Widget _stat(AppTokens t, Color accent, String label, String value,
          IconData icon) =>
      ManageCard(
        padding: const EdgeInsets.all(AppTokens.s12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(height: AppTokens.s8),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.sans(
                  size: 14, weight: FontWeight.w800, color: t.ink)),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.sans(size: 10, color: t.inkMuted)),
        ]),
      );

  Widget _contactRow(AppTokens t, IconData icon, String label, String value) =>
      Row(children: [
        Icon(icon, size: 18, color: t.inkMuted),
        const SizedBox(width: AppTokens.s8),
        SizedBox(
          width: 56,
          child: Text(label,
              style: AppType.sans(
                  size: 12, weight: FontWeight.w700, color: t.inkMuted)),
        ),
        Expanded(
          child: Text(value.isEmpty ? 'Not provided' : value,
              textAlign: TextAlign.end,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.sans(size: 13, color: t.ink)),
        ),
      ]);

  Widget _purchaseCard(AppTokens t, Map<String, dynamic> sale) {
    final total =
        _amount(sale['totalAmount'] ?? sale['total'] ?? sale['amount']);
    final id =
        (sale['saleId'] ?? sale['orderId'] ?? sale['id'] ?? 'Sale').toString();
    final method = (sale['paymentMethod'] ?? 'Unknown').toString();
    final items = sale['items'] is List ? (sale['items'] as List).length : 0;
    final date = _date(sale['createdAt'] ?? sale['date']);
    final details =
        '$items item${items == 1 ? '' : 's'} · ${method.toUpperCase()}${date == null ? '' : ' · ${DateFormat('d MMM yyyy').format(date)}'}';
    return ManageCard(
      padding: const EdgeInsets.all(AppTokens.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text(id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.sans(
                      size: 13, weight: FontWeight.w800, color: t.ink))),
          Text(formatNairaPrecise(total),
              style: AppType.sans(
                  size: 13, weight: FontWeight.w800, color: t.success)),
        ]),
        const SizedBox(height: AppTokens.s4),
        Text(details, style: AppType.sans(size: 11, color: t.inkMuted)),
      ]),
    );
  }
}
