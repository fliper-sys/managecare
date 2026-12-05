import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:provider/provider.dart';
import '../../providers/workers_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import 'payment_split.dart';

/// The checkout sheet: cashier, payment method (or a split across cash, card
/// and transfer), then confirm. Returns the method as a `String`. Shared by
/// retail, fuel and the old gas screens.
class PaymentMethodSheet extends StatefulWidget {
  final double? amount;
  final String initial;

  const PaymentMethodSheet({super.key, this.amount, this.initial = 'Cash'});

  @override
  State<PaymentMethodSheet> createState() => _PaymentMethodSheetState();
}

class _PaymentMethodSheetState extends State<PaymentMethodSheet> {
  late String _selected;
  String? _selectedCashierId;
  bool _isLoadingWorkers = true;
  final _cashController = TextEditingController();
  final _cardController = TextEditingController();
  final _transferController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;

    // Ensure workers are loaded for the current business
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final bp = context.read<BusinessProvider>();
      final businessId = bp.currentBusiness?.id;
      if (businessId != null && businessId.isNotEmpty) {
        final wp = context.read<WorkersProvider>();
        wp.setBusinessId(businessId).whenComplete(() {
          setState(() => _isLoadingWorkers = false);
          // Default cashier to owner if available
          final workers = wp.workers;
          final ownerId = bp.currentBusiness?.ownerId;
          if (ownerId != null && ownerId.isNotEmpty) {
            Map<String, dynamic>? found;
            try {
              found = workers.firstWhere((w) => (w['id'] ?? '') == ownerId);
            } catch (_) {
              found = null;
            }
            if (found != null) {
              _selectedCashierId = found['id'];
            }
          }
          // If still none, default to current user
          if (_selectedCashierId == null) {
            final auth = context.read<AuthProvider>();
            _selectedCashierId = auth.currentUser?.id;
          }
        });
      } else {
        setState(() => _isLoadingWorkers = false);
      }
    });
  }

  @override
  void dispose() {
    _cashController.dispose();
    _cardController.dispose();
    _transferController.dispose();
    super.dispose();
  }

  String? _getValidCashierId(List<Map<String, dynamic>> workers) {
    // If no selected cashier, return null
    if (_selectedCashierId == null) return null;

    // Check if the selected cashier exists in the workers list
    final exists = workers.any((w) => (w['id'] ?? '') == _selectedCashierId);
    if (exists) {
      return _selectedCashierId;
    }

    // If not found, clear the selection and return null (or first worker if preferred)
    _selectedCashierId = null;
    return null;
  }

  String? _error;

  Future<void> _onConfirmPayment() async {
    if (_selectedCashierId == null) {
      setState(() => _error = 'Select a cashier');
      return;
    }
    if (_selected == 'Multiple') {
      final cash = parseAmount(_cashController.text);
      final card = parseAmount(_cardController.text);
      final transfer = parseAmount(_transferController.text);
      if (!splitMatches(cash + card + transfer, widget.amount)) {
        setState(() => _error = 'Split payment must equal ${widget.amount!.toStringAsFixed(2)}');
        return;
      }
      Navigator.of(context).pop(splitLabel(cash, card, transfer));
      return;
    }
    Navigator.of(context).pop(_selected);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final wp = context.watch<WorkersProvider>();
    final auth = context.watch<AuthProvider>();
    final extendedWorkers = List<Map<String, dynamic>>.from(wp.workers);
    final currentUserId = auth.currentUser?.id;
    if (currentUserId != null && !wp.workers.any((w) => (w['id'] ?? '') == currentUserId)) {
      extendedWorkers.insert(0, {
        'id': currentUserId,
        'name': auth.currentUser?.fullName ?? auth.currentUser?.email ?? 'Current User',
        'fullName': auth.currentUser?.fullName,
        'email': auth.currentUser?.email,
      });
    }
    final validId = _getValidCashierId(extendedWorkers);
    String nameOf(Map<String, dynamic> w) => (w['name'] ?? w['fullName'] ?? w['email'] ?? w['id'] ?? '').toString();
    final cashierName = validId == null ? 'Select a cashier' : nameOf(extendedWorkers.firstWhere((w) => (w['id'] ?? '') == validId));
    final brand = t.brand;
    final total = parseAmount(_cashController.text) + parseAmount(_cardController.text) + parseAmount(_transferController.text);
    final remaining = widget.amount == null ? null : splitRemaining(total, widget.amount!);
    const dec = TextInputType.numberWithOptions(decimal: true);
    final decimals = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    Widget split(TextEditingController c, String label) => Padding(
          padding: const EdgeInsets.only(top: AppTokens.s8),
          child: ManageField(controller: c, accent: brand, label: label, prefixText: '₦', keyboardType: dec, inputFormatters: decimals, mono: true, onChanged: (_) => setState(() => _error = null)),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s16, AppTokens.s16, AppTokens.s16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Checkout', style: AppType.sans(size: 18, weight: FontWeight.w800, color: t.ink)),
            if (widget.amount != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s4), child: Text('Total ${formatNairaPrecise(widget.amount!)}', style: AppType.mono(size: 16, weight: FontWeight.w800, color: t.ink))),
            const SizedBox(height: AppTokens.s16),
            Text('Cashier', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s4),
            if (_isLoadingWorkers)
              const SkeletonBlock(height: 52)
            else
              TactilePressable(
                onTap: () => showActionSheet(context, title: 'Cashier', items: [
                  for (final w in extendedWorkers) ActionSheetItem(icon: Icons.person_outline_rounded, label: nameOf(w), onTap: () => setState(() {
                        _selectedCashierId = (w['id'] ?? '').toString();
                        _error = null;
                      })),
                ]),
                semanticLabel: 'Choose cashier',
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                  decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
                  child: Row(children: [
                    Expanded(child: Text(cashierName, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w700, color: validId == null ? t.inkMuted : t.ink))),
                    Icon(Icons.unfold_more_rounded, size: 18, color: t.inkFaint),
                  ]),
                ),
              ),
            const SizedBox(height: AppTokens.s16),
            Text('Payment method', style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
            const SizedBox(height: AppTokens.s4),
            Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s4, children: [
              for (final m in const ['Cash', 'Card', 'Transfer', 'Multiple']) ManageChip(label: m, on: _selected == m, accent: brand, onTap: () => setState(() {
                    _selected = m;
                    _error = null;
                  })),
            ]),
            if (_selected == 'Multiple') ...[
              split(_cashController, 'Cash amount'),
              split(_cardController, 'Card amount'),
              split(_transferController, 'Transfer amount'),
              if (remaining != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppTokens.s8),
                  child: Text(
                    remaining.abs() <= 0.01 ? 'Split matches the total' : (remaining > 0 ? '${formatNairaPrecise(remaining)} left to allocate' : '${formatNairaPrecise(-remaining)} over the total'),
                    style: AppType.sans(size: 13, color: remaining.abs() <= 0.01 ? t.success : t.warning),
                  ),
                ),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: AppTokens.s8), child: Text(_error!, style: AppType.sans(size: 13, color: t.danger))),
            const SizedBox(height: AppTokens.s16),
            TactilePressable(
              onTap: _onConfirmPayment,
              semanticLabel: 'Confirm payment',
              child: Container(height: 52, alignment: Alignment.center, decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(AppTokens.rControl)), child: Text('Confirm payment', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent))),
            ),
          ],
        ),
      ),
    );
  }
}
