import 'package:flutter/material.dart';
import '../../../shared_features/active_profile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../business_profiles/business_profiles.dart';
import '../../../core/utils/receipt_utility.dart';
import '../../../services/receipt_manager.dart';
import 'retail_invoice.dart';
import '../credit/credit_math.dart' show creditSplit;
import '../credit/credit_repository.dart';
import '../credit/retail_credit_screen.dart';
import '../history/sale_permissions.dart' show canManageCredit;
import 'retail_post_sale.dart';
import 'retail_barcode.dart';
import '../../../services/barcode_service.dart';
import '../../../services/analytics_service.dart';
import '../../../core/utils/worker_permissions.dart';
import '../history/retail_history_screen.dart';
import '../../../presentation/sales/screens/customer_tracking_screen.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/notify.dart';
import '../../../design/v2_route.dart';
import '../../../design/status_island.dart';
import '../../../design/components/components.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../shared_features/session/tenant_scope.dart';
import '../../../templates/catalogue_cart/catalogue_cart.dart';

/// Retail point of sale on v2. Reached only through `UiV2.enabledFor('retail')`.
///
/// The v2 cart is the screen's own [CartState]; at checkout it is copied into
/// the existing provider cart and `RetailProvider.checkout` does the stock
/// check, pricing, offline queue and upload, so those rules stay in one place.
class RetailPosScreen extends StatelessWidget {
  const RetailPosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null) return const SizedBox.shrink();
    return TenantScope(tenantId: id, child: const _PosBody());
  }
}

/// Saves the open carts in SharedPreferences under a key of their own, so
/// the old provider's cart cache is never touched.
class _PrefsCartStore implements CartStore {
  _PrefsCartStore(this.businessId);
  final String businessId;
  String get _key => 'ui_v2_pos_carts_$businessId';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(String? value) async {
    final p = await SharedPreferences.getInstance();
    if (value == null) {
      await p.remove(_key);
    } else {
      await p.setString(_key, value);
    }
  }
}

class _PosBody extends StatefulWidget {
  const _PosBody();
  @override
  State<_PosBody> createState() => _PosBodyState();
}

class _PosBodyState extends State<_PosBody> {
  late final CartSessions _sessions = _makeSessions();

  /// Same rules as the old POS: owners can always edit prices and discount;
  /// other roles follow `WorkerPermissions`. Tax starts at 0 and is typed at
  /// checkout, as in the old POS.
  CartSessions _makeSessions() {
    final auth = context.read<AuthProvider>();
    final role = auth.currentUser?.role ?? '';
    return CartSessions(
      canEditPrice: auth.isOwnerUser || WorkerPermissions.canEditPrice(role),
      canDiscount: auth.isOwnerUser || WorkerPermissions.canApplyDiscount(role),
    );
  }

  CartPersistence? _persistence;
  bool _restored = false;
  bool _handheld = false;

  /// Store whose products are shown; null means all stores.
  String? _storeFilter;
  final _handheldController = TextEditingController();
  final _handheldFocus = FocusNode();
  final Map<String, Map<String, dynamic>> _sales = {}; // receipt reference -> sale map

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = context.read<BusinessProvider>().currentBusiness?.id;
      if (id == null) return;
      context.read<RetailProvider>().initialize(id);
      _persistence = CartPersistence(_sessions, _PrefsCartStore(id));
      final customers = context.read<CustomerProvider>();
      if (customers.customers.isEmpty) customers.loadCustomers();
    });
  }

  /// Once the catalogue has loaded, bring back carts saved last time.
  Future<void> _restoreOnce(List<CatalogueItem> items) async {
    final p = _persistence;
    if (_restored || p == null || items.isEmpty) return;
    _restored = true;
    final changed = await p.restore({for (final i in items) i.id: i});
    if (!mounted || changed <= 0) return;
    notify(context, 'Carts restored', subtitle: '$changed ${changed == 1 ? 'item was' : 'items were'} removed or reduced: stock changed', badge: 'CHECK', tone: IslandTone.warn);
  }

  @override
  void dispose() {
    _persistence?.flush();
    _persistence?.dispose();
    _handheldController.dispose();
    _handheldFocus.dispose();
    _sessions.dispose();
    super.dispose();
  }

  /// Fuel is sold from the pump screens, not the shop POS. Same test as the
  /// old POS (`_isFuelProduct`).
  static bool _isFuel(Product p) {
    final text = [p.category, p.name, p.unit].join(' ').toLowerCase();
    return text.contains('fuel') ||
        text.contains('petrol') ||
        text.contains('petroleum') ||
        text.contains('diesel') ||
        text.contains('kerosene') ||
        text.contains('pump') ||
        text.contains('gas');
  }

  List<CatalogueItem> _items(RetailProvider r) => [
        for (final p in r.products.where((p) => !_isFuel(p)))
          CatalogueItem(
            id: p.id,
            name: p.name,
            price: p.price,
            stock: p.stock,
            category: p.category,
            unit: p.unit,
            emoji: p.emoji,
            wholesalePrice: p.hasWholesalePricing ? p.wholesalePrice : null,
            wholesaleUnit: p.resolvedSaleUnit,
            wholesaleMultiplier: p.resolvedSaleUnitMultiplier,
            barcode: p.barcode,
          ),
      ];

  static String _name(PayMethod m) => switch (m) {
        PayMethod.cash => 'Cash',
        PayMethod.transfer => 'Transfer',
        PayMethod.card => 'Card',
        PayMethod.credit => 'Credit',
      };

  /// Copies the v2 cart into the provider cart, records the sale, and builds
  /// the receipt. A failure leaves the provider cart empty again.
  Future<SaleReceipt> _complete(CartState cart, CheckoutInput input) async {
    final retail = context.read<RetailProvider>();
    final auth = context.read<AuthProvider>();
    final business = context.read<BusinessProvider>().currentBusiness;
    final lines = cart.lines;
    final subtotal = cart.subtotal;
    final total = cart.total;
    final tax = cart.taxAmount;
    final discount = cart.discount;
    final overrides = cart.overrides;
    final onCredit = input.splits.isEmpty && input.method == PayMethod.credit;
    final cs = onCredit ? creditSplit(total: total, deposit: input.creditDeposit) : null;
    final creditAmount = cs?.onCredit ?? 0.0;
    final mixedCredit = onCredit && cs!.paidNow > 0 && cs.onCredit > 0;
    // A deposit is taken in cash; the rest is owed.
    final receiptSplits = mixedCredit
        ? [PaymentSplit(PayMethod.cash, cs!.paidNow), PaymentSplit(PayMethod.credit, cs.onCredit)]
        : input.splits;
    final split = receiptSplits.isNotEmpty;
    final pm = split ? 'Mixed' : _name(input.method!);
    final breakdown = split
        ? [for (final s in receiptSplits) {'method': s.method.name, 'amount': s.amount}]
        : [
            {'method': input.method!.name, 'amount': total}
          ];
    final dueDays = input.creditDueDays;
    final creditDue = creditAmount > 0 && dueDays != null ? DateTime.now().add(Duration(days: dueDays)) : null;
    final creditDueText = creditDue == null
        ? null
        : '${creditDue.year}-${creditDue.month.toString().padLeft(2, '0')}-${creditDue.day.toString().padLeft(2, '0')}';
    final cartLabel = retail.activeCartLabel;
    final cartId = retail.activeCartId;
    final itemCount = lines.fold<int>(0, (a, l) => a + l.qty);

    String? storeName;
    for (final st in retail.stores) {
      if (st.id == input.storeId) storeName = st.name;
    }

    retail.clearCart();
    bool queued;
    try {
      for (final l in lines) {
        retail.addToCart(l.item.id, qty: l.qty, pricingMode: l.mode.name);
      }
      queued = await retail.checkout(
        // Same strings the old POS sends: a capitalised name, or Mixed with a
        // lower-case breakdown.
        paymentMethod: pm,
        paymentBreakdown: breakdown,
        tax: cart.taxPercent,
        discount: discount,
        priceOverrides: overrides.isEmpty ? null : overrides,
        storeId: input.storeId,
        customerName: input.customer,
        customerId: input.customerRef?.id,
        customerEmail: input.customerRef?.email,
        workerId: auth.currentUser?.id,
        workerName: auth.currentUser?.fullName,
        creditAmount: creditAmount,
        creditDueDate: creditDueText,
      );
    } catch (_) {
      retail.clearCart();
      rethrow;
    }

    final reference = ReceiptUtility.generateReferenceId(business?.name);
    final now = DateTime.now();
    // Same shape the old POS passes to receipts and emails.
    final sale = <String, dynamic>{
      'id': 'SALE-${now.millisecondsSinceEpoch}',
      'referenceId': reference,
      'cartId': cartId,
      'cartLabel': cartLabel,
      'items': [
        for (final l in lines)
          {
            'productId': l.item.id,
            'productName': l.item.name,
            'name': l.item.name,
            'quantity': l.qty,
            'unitPrice': l.unitPrice,
            'price': l.unitPrice,
            'pricingMode': l.mode.name,
            'inventoryUnit': l.item.unit,
            'saleUnit': l.mode == PriceMode.wholesale && l.item.wholesaleUnit.isNotEmpty ? l.item.wholesaleUnit : l.item.unit,
            'saleUnitMultiplier': l.multiplier,
            'inventoryQuantity': l.inventoryQty,
            'total': l.total,
          },
      ],
      'subtotal': subtotal,
      'tax': tax,
      'taxRate': cart.taxPercent,
      'discount': discount,
      'total': total,
      'paymentMethod': pm,
      'paymentBreakdown': breakdown,
      'customerId': input.customerRef?.id,
      'customerEmail': input.customerRef?.email,
      'customerName': input.customer,
      'createdAt': now,
      if (input.storeId != null && input.storeId!.isNotEmpty) 'storeId': input.storeId,
      if (storeName != null && storeName.isNotEmpty) 'storeName': storeName,
    };
    _sales[reference] = sale;

    // Same follow-up as the old POS: update the customer's totals once the
    // sale has uploaded. A queued sale updates them when it syncs.
    final ref = input.customerRef;
    if (!queued && ref != null && mounted) {
      try {
        await context.read<CustomerProvider>().updateCustomerAfterPurchase(ref.id, total);
      } catch (_) {
        // The sale is recorded; the customer summary can catch up later.
      }
    }

    // Emails, owner alert, sync badge and offline stock run in the background
    // so the receipt shows at once.
    if (mounted) {
      runRetailPostSale(
        context,
        sale: sale,
        savedOffline: queued,
        itemCount: itemCount,
        totalBefore: total,
        cartLabel: cartLabel,
        customerPhone: ref?.phone,
      );
    }

    return SaleReceipt(
      reference: reference,
      when: now,
      lines: lines,
      total: total,
      method: split ? null : input.method,
      splits: receiptSplits,
      customer: input.customer,
      queuedOffline: queued,
      tax: tax,
      discount: discount,
    );
  }

  /// Adds the product for a scanned or typed code. Same matching, messages and
  /// analytics event as the old POS.
  Future<void> _onBarcode(String code, {required String source, required List<CatalogueItem> items}) async {
    final b = code.trim();
    if (b.isEmpty) return;
    if (!await BarcodeService().validateBarcode(b)) {
      notify(context, 'Invalid barcode', subtitle: b, badge: 'SCAN', tone: IslandTone.warn);
      return;
    }
    final id = findIdForBarcode(b, [for (final i in items) (id: i.id, barcode: i.barcode)]);
    final item = id == null ? null : items.firstWhere((i) => i.id == id);
    if (item == null) {
      notify(context, 'No product found', subtitle: b, badge: 'SCAN', tone: IslandTone.warn);
      return;
    }
    if (!_sessions.active.add(item)) {
      notify(context, 'No more in stock', subtitle: item.name, badge: 'STOCK', tone: IslandTone.warn);
      return;
    }
    try {
      await AnalyticsService().logEvent('barcode_scanned', {
        'barcode': b,
        'productId': item.id,
        'productName': item.name,
        'business_type': context.read<BusinessProvider>().currentBusiness?.businessType ?? 'retail',
        'source': source,
        'matchType': (item.barcode ?? '').trim() == b ? 'exact' : 'fuzzy',
      });
    } catch (_) {}
    notify(context, 'Added to cart', subtitle: item.name, badge: 'SCAN');
  }

  Future<void> _scanWithCamera(List<CatalogueItem> items) async {
    try {
      final code = await BarcodeService().scanBarcode(context);
      if (code != null && code.isNotEmpty && mounted) await _onBarcode(code, source: 'camera', items: items);
    } catch (e) {
      if (mounted) notify(context, 'Scan error', subtitle: '$e', badge: 'FAILED', tone: IslandTone.warn);
    }
  }

  /// Print, share or download, through the same receipt manager as the old POS.
  Future<void> _receiptActions(SaleReceipt r) async {
    final sale = _sales[r.reference];
    if (sale == null || !mounted) return;
    await ReceiptManager.handlePostSale(context, sale);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final retail = context.watch<RetailProvider>();
    final profile = activeProfile(context);
    final items = _items(retail);
    final customers = context.watch<CustomerProvider>().customers;
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreOnce(items));

    return Scaffold(
      body: AmbientBackground(
        maxContentWidth: 720,
        accent: profile.accent,
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s16, 0),
              child: Row(children: [
                ManageIconButton(
                  tooltip: 'Back',
                  icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(child: Text(profile.terms.newSale, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ManageIconButton(
                  tooltip: 'Scan barcode',
                  icon: Icon(Icons.qr_code_scanner_rounded, color: t.ink),
                  onPressed: () => _scanWithCamera(items),
                ),
                ManageIconButton(
                  tooltip: 'More',
                  icon: Icon(Icons.more_horiz_rounded, color: t.ink),
                  onPressed: () => showActionSheet(context, title: profile.terms.newSale, items: [
                    ActionSheetItem(
                      icon: Icons.refresh_rounded,
                      label: 'Refresh products',
                      hint: 'Reload stock and prices',
                      onTap: () => context.read<RetailProvider>().loadProducts(storeId: _storeFilter, forceRefresh: true),
                    ),
                    ActionSheetItem(
                      icon: _handheld ? Icons.keyboard_hide : Icons.keyboard,
                      label: _handheld ? 'Hide handheld scanner field' : 'Handheld scanner mode',
                      hint: 'Type or scan codes into a field',
                      onTap: () => setState(() => _handheld = !_handheld),
                    ),
                    ActionSheetItem(
                      icon: Icons.history_rounded,
                      label: 'Sales history',
                      onTap: () => Navigator.of(context).push(v2Route<void>((_) => const RetailHistoryScreen())),
                    ),
                    ActionSheetItem(
                      icon: Icons.people_rounded,
                      label: 'Customer tracking',
                      onTap: () => Navigator.of(context).push(v2Route<void>((_) => const CustomerTrackingScreen())),
                    ),
                    if (canManageCredit(context.read<AuthProvider>()))
                      ActionSheetItem(
                        icon: Icons.account_balance_wallet_rounded,
                        label: 'Credit',
                        hint: 'Who owes you, repayments, limits',
                        onTap: () => Navigator.of(context).push(v2Route<void>((_) => const RetailCreditScreen())),
                      ),
                  ]),
                ),
              ]),
            ),
            if (_handheld)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s16, 0, AppTokens.s16, AppTokens.s8),
                child: ManageField(
                  controller: _handheldController,
                  focusNode: _handheldFocus,
                  autofocus: true,
                  accent: profile.accent,
                  prefixIcon: Icons.qr_code_scanner_rounded,
                  hint: 'Scan barcode with handheld scanner...',
                  onSubmitted: (v) async {
                    await _onBarcode(v, source: 'handheld', items: items);
                    _handheldController.clear();
                    Future.delayed(const Duration(milliseconds: 50), () {
                      if (mounted) _handheldFocus.requestFocus();
                    });
                  },
                ),
              ),
            if (retail.stores.length > 1) _StoreFilter(
              stores: retail.stores,
              selected: _storeFilter,
              onSelected: (id) {
                setState(() => _storeFilter = id);
                context.read<RetailProvider>().loadProducts(storeId: id, forceRefresh: true);
              },
              accent: profile.accent,
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: _sessions,
                builder: (context, _) => CatalogueCartView(
                key: ValueKey(_sessions.activeIndex),
                sessions: _sessions,
                items: items,
                cart: _sessions.active,
                terms: profile.terms,
                accent: profile.accent,
                isLoading: retail.isLoading && retail.products.isEmpty,
                onOutOfStock: (item) => notify(context, 'No more in stock', subtitle: item.name, badge: 'STOCK', tone: IslandTone.warn),
                onCheckout: () {
                  final cart = _sessions.active;
                  showCheckoutSheet(
                    context,
                    cart: cart,
                    terms: profile.terms,
                    accent: profile.accent,
                    methods: const [PayMethod.cash, PayMethod.transfer, PayMethod.card, PayMethod.credit],
                    stores: [for (final s in retail.stores) StoreOption(s.id, s.name)],
                    initialStoreId: _storeFilter,
                    customers: [for (final c in customers) CustomerOption(id: c.id, name: c.name, phone: c.phone, email: c.email)],
                    onComplete: (input) => _complete(cart, input),
                    onReceiptActions: _receiptActions,
                    onInvoice: (input) => createRetailInvoice(context, cart: cart, input: input),
                    creditLookup: (c) async {
                      final id = context.read<BusinessProvider>().currentBusiness?.id;
                      if (id == null) return null;
                      final s = await CreditRepository(id).standing(c.id);
                      return CreditView(limit: s.limit, balance: s.balance);
                    },
                  );
                },
              )),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StoreFilter extends StatelessWidget {
  const _StoreFilter({required this.stores, required this.selected, required this.onSelected, required this.accent});
  final List<dynamic> stores;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    Widget chip(String label, String? id) {
      final on = selected == id;
      return Padding(
        padding: const EdgeInsets.only(right: AppTokens.s8),
        child: TactilePressable(
          onTap: () => onSelected(id),
          semanticLabel: label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppTokens.tint(accent, amount: 0.16) : t.raised,
              borderRadius: BorderRadius.circular(AppTokens.rControl),
              border: Border.all(color: on ? accent.withValues(alpha: 0.55) : t.line),
            ),
            child: Text(label, style: AppType.sans(size: 12, weight: FontWeight.w700, color: on ? t.ink : t.inkMuted)),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s4, AppTokens.s16, 0),
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.s8),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(AppTokens.rCard),
          border: Border.all(color: t.line),
          boxShadow: t.cardShadow,
        ),
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: AppTokens.s8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.storefront_rounded, size: 17, color: accent),
                const SizedBox(width: 6),
                Text('STORE', style: AppType.sans(size: 10, weight: FontWeight.w800, color: t.inkMuted, letterSpacing: 0.6)),
                const SizedBox(width: AppTokens.s8),
                Container(width: 1, height: 22, color: t.line),
                const SizedBox(width: AppTokens.s8),
              ]),
            ),
            chip('All stores', null),
            for (final s in stores) chip(s.name as String, s.id as String),
          ],
        ),
      ),
    );
  }
}
