import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart';
import '../../../data/repositories/customer_repository_impl.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../shared_features/active_profile.dart';
import 'customer_math.dart';

/// Customers: search, open, add and delete, with the same repository calls as
/// the old list.
class RetailCustomerListScreen extends StatefulWidget {
  const RetailCustomerListScreen({super.key});
  @override
  State<RetailCustomerListScreen> createState() => _State();
}

class _State extends State<RetailCustomerListScreen> {
  late final CustomerRepositoryImpl _repo = CustomerRepositoryImpl(firestore: FirebaseFirestore.instance);
  final _search = TextEditingController();
  List<Map<String, dynamic>> _customers = [];
  bool _loading = true;
  String? _error;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _customers.isEmpty;
      _error = null;
    });
    final id = context.read<BusinessProvider>().currentBusiness?.id ?? '';
    if (id.isEmpty) {
      setState(() {
        _error = 'No business selected';
        _loading = false;
      });
      return;
    }
    try {
      final list = await _repo.getCustomers(id);
      if (!mounted) return;
      setState(() {
        _customers = list.cast<Map<String, dynamic>>().map((e) => Map<String, dynamic>.from(e)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load customers: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _add() async {
    await Navigator.pushNamed(context, Routes.customersAdd);
    if (mounted) _load();
  }

  Future<void> _delete(Map<String, dynamic> c) async {
    final ok = await showManageDialog<bool>(
      context,
      title: 'Delete customer',
      message: 'Delete ${customerName(c)}? This cannot be undone.',
      actions: const [DialogAction('Cancel', false), DialogAction('Delete', true, destructive: true)],
    );
    if (ok != true) return;
    try {
      await _repo.deleteCustomer(customerId(c));
      if (!mounted) return;
      notify(context, 'Customer deleted', subtitle: customerName(c));
      _load();
    } catch (e) {
      if (mounted) notify(context, 'Failed to delete customer', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final shown = filterCustomers(_customers, _q);
    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
              child: Row(children: [
                ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                Expanded(child: Text('Customers', style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(tooltip: 'Refresh', icon: Icon(Icons.refresh_rounded, color: t.ink), onPressed: _load),
                ManageIconButton(tooltip: 'Add customer', icon: Icon(Icons.person_add_alt_1_rounded, color: t.ink), onPressed: _add),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s8),
              child: ManageField(controller: _search, accent: accent, label: 'Search', hint: 'Name, phone or email', prefixIcon: Icons.search_rounded, onChanged: (v) => setState(() => _q = v)),
            ),
            Expanded(child: _body(t, accent, shown)),
          ]),
        ),
      ),
    );
  }

  Widget _body(AppTokens t, Color accent, List<Map<String, dynamic>> shown) {
    if (_loading) {
      return ListView(padding: const EdgeInsets.all(AppTokens.s16), children: const [SkeletonBlock(height: 72), SizedBox(height: AppTokens.s8), SkeletonBlock(height: 72), SizedBox(height: AppTokens.s8), SkeletonBlock(height: 72)]);
    }
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(_error!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted)),
        const SizedBox(height: AppTokens.s12),
        ManageChip(label: 'Retry', icon: Icons.refresh_rounded, on: true, accent: accent, onTap: _load),
      ])));
    }
    if (_customers.isEmpty || shown.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.people_outline_rounded, size: 48, color: t.inkFaint),
        const SizedBox(height: AppTokens.s12),
        Text(_customers.isEmpty ? 'No customers yet' : 'No customers match your search', style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
        if (_customers.isEmpty) ...[
          const SizedBox(height: AppTokens.s12),
          ManageChip(label: 'Add customer', icon: Icons.add_rounded, on: true, accent: accent, onTap: _add),
        ],
      ])));
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: accent,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, AppTokens.s32),
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final c = shown[i];
          final id = customerId(c);
          final name = customerName(c);
          return Padding(
            padding: const EdgeInsets.only(bottom: AppTokens.s8),
            child: StaggerIn(
              index: i,
              child: ManageCard(
                onTap: () => Navigator.pushNamed(context, Routes.customerDetails, arguments: {'customerId': id}),
                semanticLabel: 'Open $name',
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s12, AppTokens.s4, AppTokens.s12),
                child: Row(children: [
                  CircleAvatar(radius: 20, backgroundColor: AppTokens.tint(accent, amount: 0.18), child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: AppType.sans(size: 15, weight: FontWeight.w800, color: accent))),
                  const SizedBox(width: AppTokens.s12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                    Text(customerPhone(c), style: AppType.sans(size: 12, color: t.inkMuted)),
                    Text(purchasesLabel(c['totalPurchases']), style: AppType.mono(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
                  ])),
                  if (id.isNotEmpty) ManageIconButton(tooltip: 'Delete customer', icon: Icon(Icons.delete_outline_rounded, color: t.danger), onPressed: () => _delete(c)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
