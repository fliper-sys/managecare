import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../business_profiles/business_profile.dart';
import '../../design/app_tokens.dart';
import '../../features/retail/credit/credit_math.dart' show creditProblem, creditSplit;
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/format.dart';
import '../../design/motion.dart';
import '../../design/naira_input_formatter.dart';
import 'cart_models.dart';
import 'price_editor.dart';
import 'receipt_card.dart';

/// Records the sale and returns the receipt, or throws.
typedef CompleteSale = Future<SaleReceipt> Function(CheckoutInput input);

/// The one checkout sheet for the catalogue-and-cart family. Replaces the
/// three separate checkout sheets in the old retail, bakery and drink flows.
Future<void> showCheckoutSheet(
  BuildContext context, {
  required CartState cart,
  required Terms terms,
  required Color accent,
  required CompleteSale onComplete,
  List<PayMethod> methods = const [PayMethod.cash, PayMethod.transfer, PayMethod.card, PayMethod.credit],
  List<StoreOption> stores = const [],
  String? initialStoreId,
  bool allowSplit = true,
  List<CustomerOption> customers = const [],
  Future<void> Function(SaleReceipt receipt)? onReceiptActions,
  Future<void> Function(CheckoutInput input)? onInvoice,
  CreditLookup? creditLookup,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => CheckoutSheet(
      cart: cart,
      terms: terms,
      accent: accent,
      onComplete: onComplete,
      methods: methods,
      stores: stores,
      initialStoreId: initialStoreId,
      allowSplit: allowSplit,
      customers: customers,
      onReceiptActions: onReceiptActions,
      onInvoice: onInvoice,
      creditLookup: creditLookup,
    ),
  );
}

enum _Phase { review, processing, done, failed }

class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({
    super.key,
    required this.cart,
    required this.terms,
    required this.accent,
    required this.onComplete,
    this.methods = const [PayMethod.cash, PayMethod.transfer, PayMethod.card, PayMethod.credit],
    this.stores = const [],
    this.initialStoreId,
    this.allowSplit = true,
    this.customers = const [],
    this.onReceiptActions,
    this.onInvoice,
    this.creditLookup,
  });

  /// Checks a customer's credit limit. When null, the credit method is a
  /// plain label and no limit is checked.
  final CreditLookup? creditLookup;

  /// When set, the review step shows "Create invoice": the cart, customer, tax
  /// and discount as chosen so far, without recording a sale.
  final Future<void> Function(CheckoutInput input)? onInvoice;

  /// Opens print, share or download for the finished sale.
  final Future<void> Function(SaleReceipt receipt)? onReceiptActions;
  final List<CustomerOption> customers;
  final CartState cart;
  final Terms terms;
  final Color accent;
  final CompleteSale onComplete;
  final List<PayMethod> methods;
  final List<StoreOption> stores;
  final String? initialStoreId;
  final bool allowSplit;

  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  _Phase _phase = _Phase.review;
  late PayMethod _method = widget.methods.first;
  CreditView? _credit;
  bool _creditLoading = false;
  int? _dueDays;
  final _deposit = TextEditingController();

  /// Credit mode: one credit payment, in a flow that can check the limit.
  bool get _creditMode => !_split && _method == PayMethod.credit && widget.creditLookup != null;
  double get _creditPart => creditSplit(total: widget.cart.total, deposit: _num(_deposit)).onCredit;
  String? get _creditProblem {
    if (!_creditMode) return null;
    final c = _credit;
    if (_picked != null && c == null) return _creditLoading ? 'Checking credit…' : 'Could not check credit. Check your connection.';
    return creditProblem(hasCustomer: _picked != null, amount: _creditPart, room: c?.room ?? 0, limit: c?.limit ?? 0);
  }

  Future<void> _loadCredit() async {
    final c = _picked;
    if (!_creditMode || c == null) {
      if (mounted) setState(() => _credit = null);
      return;
    }
    setState(() {
      _creditLoading = true;
      _credit = null;
    });
    CreditView? v;
    try {
      v = await widget.creditLookup!(c);
    } catch (_) {
      v = null;
    }
    if (!mounted || _picked?.id != c.id) return;
    setState(() {
      _credit = v;
      _creditLoading = false;
    });
  }
  bool _split = false;
  late String? _storeId = widget.initialStoreId ?? (widget.stores.isEmpty ? null : widget.stores.first.id);
  SaleReceipt? _receipt;
  CustomerOption? _picked;
  final _customer = TextEditingController();
  late final _tax = TextEditingController(text: widget.cart.taxPercent == 0 ? '0' : widget.cart.taxPercent.toString());
  final _discount = TextEditingController();
  final _cash = TextEditingController();
  final _card = TextEditingController();
  final _transfer = TextEditingController();

  static const _splitMethods = [PayMethod.cash, PayMethod.card, PayMethod.transfer];

  @override
  void dispose() {
    for (final c in [_customer, _tax, _discount, _cash, _card, _transfer, _deposit]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => parseNaira(c.text) ?? 0;

  List<PaymentSplit> get _splits => [
        PaymentSplit(PayMethod.cash, _num(_cash)),
        PaymentSplit(PayMethod.card, _num(_card)),
        PaymentSplit(PayMethod.transfer, _num(_transfer)),
      ].where((s) => s.amount > 0).toList();

  double get _splitSum => _splits.fold(0.0, (a, s) => a + s.amount);

  /// A split must add up to the total, to the nearest naira.
  bool get _splitOk => (_splitSum - widget.cart.total).abs() < 1;

  bool get _canSubmit => _phase != _Phase.processing && !widget.cart.isEmpty && (!_split || _splitOk) && (!_creditMode || _creditProblem == null);

  Future<void> _invoice() async {
    final name = _customer.text.trim();
    await widget.onInvoice!(CheckoutInput(
      method: _split ? null : _method,
      customer: _picked?.name ?? (name.isEmpty ? null : name),
      customerRef: _picked,
      storeId: _storeId,
    ));
  }

  Future<void> _submit() async {
    if (!_canSubmit) return; // also blocks a double submit
    setState(() => _phase = _Phase.processing);
    try {
      final name = _customer.text.trim();
      final r = await widget.onComplete(CheckoutInput(
        method: _split ? null : _method,
        customer: _picked?.name ?? (name.isEmpty ? null : name),
        customerRef: _picked,
        splits: _split ? _splits : const [],
        storeId: _storeId,
        creditDeposit: _creditMode ? creditSplit(total: widget.cart.total, deposit: _num(_deposit)).paidNow : 0,
        creditDueDays: _creditMode && _creditPart > 0 ? _dueDays : null,
      ));
      widget.cart.clear();
      if (!mounted) return;
      setState(() {
        _receipt = r;
        _phase = _Phase.done;
      });
    } catch (_) {
      if (mounted) setState(() => _phase = _Phase.failed);
    }
  }

  Future<void> _pickCustomer() async {
    final chosen = await showManageSheet<Object>(
      context,
      title: widget.terms.customer,
      builder: (ctx) => _CustomerList(customers: widget.customers, accent: widget.accent, walkIn: widget.terms.walkIn),
    );
    if (chosen is CustomerOption) {
      setState(() => _picked = chosen);
      _loadCredit();
    } else if (chosen == 'walkin') {
      setState(() {
        _picked = null;
        _credit = null;
      });
    }
  }

  Future<void> _editPrice(CartLine l) => showPriceEditor(context, widget.cart, l);

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return PopScope(
      canPop: _phase != _Phase.processing,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AppTokens.rSheet)),
            border: Border(top: BorderSide(color: t.line)),
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTokens.s16),
              child: AnimatedSwitcher(
                duration: Motion.scaled(context, Motion.enter),
                child: KeyedSubtree(key: ValueKey(_phase == _Phase.done), child: _content(t)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Retail / Wholesale for one cart line: two joined segments, so it reads as
  /// a price setting and not as a payment or store choice.
  Widget _priceModeToggle(AppTokens t, PriceMode current, ValueChanged<PriceMode>? onChanged) {
    Widget seg(PriceMode m, String label) {
      final on = current == m;
      return TactilePressable(
        onTap: onChanged == null ? null : () => onChanged(m),
        semanticLabel: '$label price${on ? ', selected' : ''}',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 36, minWidth: 84),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
          decoration: BoxDecoration(color: on ? AppTokens.tint(widget.accent, amount: 0.2) : Colors.transparent, borderRadius: BorderRadius.circular(AppTokens.rControl - 2)),
          child: Text(label, style: AppType.sans(size: 12, weight: FontWeight.w700, color: on ? t.ink : t.inkMuted)),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: AppTokens.s8),
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg(PriceMode.retail, 'Retail'), seg(PriceMode.wholesale, 'Wholesale')]),
    );
  }

  Widget _sectionLabel(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(left: 2),
        child: Text(text.toUpperCase(), style: AppType.sans(size: 10, weight: FontWeight.w800, color: t.inkFaint, height: 1.2)),
      );

  /// A store is a place, so it is a pill with a shop icon and a tick when
  /// chosen. It does not look like a payment tile or a plain chip.
  Widget _storeChip(AppTokens t, String label, bool on, VoidCallback? tap) => _pill(t, label, on, tap, Icons.storefront_outlined, 'Store $label${on ? ', selected' : ''}');

  Widget _pill(AppTokens t, String label, bool on, VoidCallback? tap, IconData icon, String semantic) => TactilePressable(
        onTap: tap,
        semanticLabel: semantic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
          decoration: BoxDecoration(
            color: on ? AppTokens.tint(widget.accent, amount: 0.16) : t.raised,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? widget.accent : t.line, width: on ? 1.6 : 1),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: on ? widget.accent : t.inkMuted),
            const SizedBox(width: AppTokens.s8),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 13, weight: FontWeight.w700, color: on ? t.ink : t.inkMuted))),
            if (on) ...[const SizedBox(width: AppTokens.s8), Icon(Icons.check_circle_rounded, size: 16, color: widget.accent)],
          ]),
        ),
      );

  static IconData _methodIcon(PayMethod m) => switch (m) {
        PayMethod.cash => Icons.payments_outlined,
        PayMethod.transfer => Icons.account_balance_outlined,
        PayMethod.card => Icons.credit_card_rounded,
        PayMethod.credit => Icons.account_balance_wallet_outlined,
      };

  /// Payment methods are tiles: an icon over the name, equal widths, the
  /// chosen one filled with the accent.
  Widget _methodTiles(AppTokens t, bool busy) {
    final entries = <({String label, IconData icon, bool on, VoidCallback? tap})>[
      for (final m in widget.methods)
        (
          label: m.label,
          icon: _methodIcon(m),
          on: !_split && m == _method,
          tap: busy ? null : () { setState(() { _split = false; _method = m; }); _loadCredit(); },
        ),
      if (widget.allowSplit) (label: 'Split', icon: Icons.call_split_rounded, on: _split, tap: busy ? null : () => setState(() => _split = true)),
    ];
    return LayoutBuilder(builder: (context, c) {
      const gap = AppTokens.s8;
      final perRow = entries.length <= 4 ? entries.length : 3;
      final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final e in entries)
          SizedBox(
            width: w,
            child: TactilePressable(
              onTap: e.tap,
              semanticLabel: 'Pay with ${e.label}${e.on ? ', selected' : ''}',
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 64,
                decoration: BoxDecoration(
                  color: e.on ? widget.accent : t.raised,
                  borderRadius: BorderRadius.circular(AppTokens.rControl),
                  border: Border.all(color: e.on ? widget.accent : t.line),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(e.icon, size: 22, color: e.on ? t.onAccent : t.inkMuted),
                  const SizedBox(height: 4),
                  Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 12, weight: FontWeight.w700, color: e.on ? t.onAccent : t.ink)),
                ]),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _amountField(AppTokens t, String label, TextEditingController c, bool busy) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s8),
        child: ManageField(
          controller: c,
          enabled: !busy,
          accent: widget.accent,
          mono: true,
          label: label,
          prefixText: '₦ ',
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: const [NairaInputFormatter()],
        ),
      );

  Widget _content(AppTokens t) {
    if (_phase == _Phase.done && _receipt != null) {
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ReceiptCard(receipt: _receipt!, title: widget.terms.doneTitle, accent: widget.accent),
        if (_receipt!.queuedOffline) ...[
          const SizedBox(height: AppTokens.s12),
          Container(
            padding: const EdgeInsets.all(AppTokens.s12),
            decoration: BoxDecoration(color: t.warningBg, borderRadius: BorderRadius.circular(AppTokens.rControl)),
            child: Text('Saved on this device. It uploads when you are back online.',
                style: AppType.sans(size: 13, weight: FontWeight.w600, color: t.warning)),
          ),
        ],
        const SizedBox(height: AppTokens.s16),
        if (widget.onReceiptActions != null) ...[
          TactilePressable(
            onTap: () => widget.onReceiptActions!(_receipt!),
            semanticLabel: 'Print or share receipt',
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTokens.rControl),
                border: Border.all(color: widget.accent),
              ),
              child: Text('Print or share receipt', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
            ),
          ),
          const SizedBox(height: AppTokens.s8),
        ],
        _Primary(label: widget.terms.newSale, accent: widget.accent, onTap: () => Navigator.of(context).pop()),
      ]);
    }
    final busy = _phase == _Phase.processing;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Review ${widget.terms.sale.toLowerCase()}', style: AppType.sans(size: 18, weight: FontWeight.w800, color: t.ink)),
      if (widget.cart.canEditPrice) Text('Tap a line to change its price', style: AppType.sans(size: 12, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s12),
      ListenableBuilder(
        listenable: widget.cart,
        builder: (_, __) => Column(children: [
          for (final l in widget.cart.lines) ...[
            TactilePressable(
              onTap: (busy || !widget.cart.canEditPrice) ? null : () => _editPrice(l),
              semanticLabel: 'Edit price of ${l.item.name}',
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${l.qty} × ${l.item.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, color: t.ink)),
                      if (l.overridden || l.mode == PriceMode.wholesale)
                        Text(l.overridden ? 'Custom price ${formatNairaPrecise(l.unitPrice)}' : 'Wholesale ${formatNairaPrecise(l.unitPrice)}${l.item.wholesaleUnit.isEmpty ? '' : ' per ${l.item.wholesaleUnit}'}',
                            style: AppType.sans(size: 11, color: l.overridden ? t.warning : t.inkMuted)),
                    ]),
                  ),
                  Text(formatNairaPrecise(l.total), style: AppType.mono(size: 14, color: t.ink)),
                  const SizedBox(width: AppTokens.s8),
                  if (widget.cart.canEditPrice) Icon(Icons.edit_outlined, size: 18, color: l.overridden ? t.warning : t.inkMuted),
                ]),
              ),
            ),
            if (l.item.hasWholesale)
              Align(
                alignment: Alignment.centerLeft,
                child: _priceModeToggle(t, l.mode, busy ? null : (m) => widget.cart.setLineMode(l.item.id, m)),
              ),
          ],
          Divider(color: t.line),
          _line(t, 'Subtotal', formatNairaPrecise(widget.cart.subtotal)),
          if (widget.cart.taxPercent > 0) _line(t, 'Tax ${widget.cart.taxPercent.toStringAsFixed(widget.cart.taxPercent % 1 == 0 ? 0 : 1)}%', formatNairaPrecise(widget.cart.taxAmount)),
          if (widget.cart.discount > 0) _line(t, 'Discount', '-${formatNairaPrecise(widget.cart.discount)}'),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Text('Total', style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink))),
            OdometerText(value: widget.cart.total, startFrom: widget.cart.total, duration: const Duration(milliseconds: 380), format: formatNairaPrecise, style: AppType.mono(size: 22, weight: FontWeight.w700, color: t.ink)),
          ]),
        ]),
      ),
      const SizedBox(height: AppTokens.s16),
      Row(children: [
        SizedBox(
          width: 110,
          child: ManageField(
            controller: _tax,
            enabled: !busy,
            accent: widget.accent,
            mono: true,
            label: 'Tax',
            suffixText: '%',
            onChanged: (v) => widget.cart.setTaxPercent((double.tryParse(v) ?? 0).clamp(0, 100).toDouble()),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          ),
        ),
        const SizedBox(width: AppTokens.s8),
        if (widget.cart.canDiscount) Expanded(child: _discountField(t, busy)) else const Spacer(),
      ]),
      if (widget.stores.length > 1) ...[
        const SizedBox(height: AppTokens.s16),
        _sectionLabel(t, 'Sell from'),
        const SizedBox(height: AppTokens.s8),
        Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
          for (final s in widget.stores) _storeChip(t, s.name, s.id == _storeId, busy ? null : () => setState(() => _storeId = s.id)),
        ]),
      ],
      const SizedBox(height: AppTokens.s16),
      _sectionLabel(t, 'Pay with'),
      const SizedBox(height: AppTokens.s8),
      _methodTiles(t, busy),
      if (_split) ...[
        const SizedBox(height: AppTokens.s12),
        _amountField(t, 'Cash', _cash, busy),
        _amountField(t, 'Card', _card, busy),
        _amountField(t, 'Transfer', _transfer, busy),
        Text(
          _splitOk ? 'Adds up to the total.' : 'Short by ${formatNairaPrecise((widget.cart.total - _splitSum).abs())}${_splitSum > widget.cart.total ? ' (too much)' : ''}',
          style: AppType.sans(size: 12, weight: FontWeight.w600, color: _splitOk ? t.success : t.warning),
        ),
      ],
      const SizedBox(height: AppTokens.s12),
      if (widget.customers.isNotEmpty) ...[
        TactilePressable(
          onTap: busy ? null : _pickCustomer,
          semanticLabel: 'Choose ${widget.terms.customer.toLowerCase()}',
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
            decoration: BoxDecoration(
              color: t.raised,
              borderRadius: BorderRadius.circular(AppTokens.rControl),
              border: Border.all(color: _picked == null ? t.line : widget.accent),
            ),
            child: Row(children: [
              Icon(Icons.person_outline_rounded, size: 20, color: t.inkMuted),
              const SizedBox(width: AppTokens.s8),
              Expanded(
                child: Text(_picked?.name ?? widget.terms.walkIn,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 14, weight: FontWeight.w600, color: t.ink)),
              ),
              Icon(Icons.chevron_right_rounded, color: t.inkMuted),
            ]),
          ),
        ),
        const SizedBox(height: AppTokens.s8),
      ],
      if (_picked == null)
        ManageField(
          controller: _customer,
          enabled: !busy,
          accent: widget.accent,
          hint: '${widget.terms.customer} name (optional), default ${widget.terms.walkIn}',
        ),
      if (_creditMode) ...[
        const SizedBox(height: AppTokens.s12),
        _creditPanel(t, busy),
      ],
      if (_phase == _Phase.failed) ...[
        const SizedBox(height: AppTokens.s12),
        Container(
          padding: const EdgeInsets.all(AppTokens.s12),
          decoration: BoxDecoration(color: t.dangerBg, borderRadius: BorderRadius.circular(AppTokens.rControl)),
          child: Text('Could not record the ${widget.terms.sale.toLowerCase()}. Nothing was charged. Try again.',
              style: AppType.sans(size: 13, weight: FontWeight.w600, color: t.danger)),
        ),
      ],
      const SizedBox(height: AppTokens.s16),
      _Primary(
        label: busy ? 'Recording…' : (_phase == _Phase.failed ? 'Try again' : widget.terms.completeCta),
        accent: widget.accent,
        onTap: _canSubmit ? _submit : null,
      ),
      if (widget.onInvoice != null && !busy) ...[
        const SizedBox(height: AppTokens.s8),
        _Secondary(label: 'Create invoice', icon: Icons.description_outlined, onTap: widget.cart.isEmpty ? null : _invoice),
      ],
    ]);
  }

  Widget _creditPanel(AppTokens t, bool busy) {
    final c = _credit;
    final problem = _creditProblem;
    return Container(
      padding: const EdgeInsets.all(AppTokens.s12),
      decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rControl), border: Border.all(color: t.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sell on credit', style: AppType.sans(size: 13, weight: FontWeight.w700, color: t.ink)),
        const SizedBox(height: AppTokens.s8),
        if (c != null) ...[
          _line(t, 'Credit limit', formatNairaPrecise(c.limit)),
          _line(t, 'Owes now', formatNairaPrecise(c.balance)),
          _line(t, 'Room left', formatNairaPrecise(c.room)),
          const SizedBox(height: AppTokens.s8),
        ],
        _amountField(t, 'Paid now (optional)', _deposit, busy),
        _line(t, 'Goes on credit', formatNairaPrecise(_creditPart)),
        const SizedBox(height: AppTokens.s8),
        Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
          for (final d in const <int?>[null, 7, 14, 30])
            _pill(t, d == null ? 'No due date' : 'Due in $d days', _dueDays == d, busy ? null : () => setState(() => _dueDays = d), d == null ? Icons.event_busy_outlined : Icons.event_outlined, d == null ? 'No due date' : 'Due in $d days'),
        ]),
        if (problem != null) ...[
          const SizedBox(height: AppTokens.s8),
          Text(problem, style: AppType.sans(size: 12, weight: FontWeight.w600, color: t.warning)),
        ],
      ]),
    );
  }

  Widget _discountField(AppTokens t, bool busy) => ManageField(
        controller: _discount,
        enabled: !busy,
        accent: widget.accent,
        mono: true,
        label: 'Discount',
        prefixText: '₦ ',
        onChanged: (v) => widget.cart.setDiscount(parseNaira(v) ?? 0),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [NairaInputFormatter()],
      );

  Widget _line(AppTokens t, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(k, style: AppType.sans(size: 13, color: t.inkMuted))),
          Text(v, style: AppType.mono(size: 13, color: t.inkMuted)),
        ]),
      );
}

class _Secondary extends StatelessWidget {
  const _Secondary({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Opacity(
        opacity: onTap == null ? 0.6 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.raised,
            borderRadius: BorderRadius.circular(AppTokens.rControl),
            border: Border.all(color: t.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: t.ink),
            const SizedBox(width: AppTokens.s8),
            Text(label, style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
          ]),
        ),
      ),
    );
  }
}

class _Primary extends StatelessWidget {
  const _Primary({required this.label, required this.accent, required this.onTap});
  final String label;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Opacity(
        opacity: onTap == null ? 0.6 : 1,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
          child: Text(label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
        ),
      ),
    );
  }
}

class _CustomerList extends StatefulWidget {
  const _CustomerList({required this.customers, required this.accent, required this.walkIn});
  final List<CustomerOption> customers;
  final Color accent;
  final String walkIn;

  @override
  State<_CustomerList> createState() => _CustomerListState();
}

class _CustomerListState extends State<_CustomerList> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final q = _q.trim().toLowerCase();
    final shown = [
      for (final c in widget.customers)
        if (q.isEmpty || c.name.toLowerCase().contains(q) || (c.phone ?? '').contains(q)) c,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(
          accent: widget.accent,
          hint: 'Search name or phone',
          prefixIcon: Icons.search_rounded,
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: AppTokens.s8),
        TactilePressable(
          onTap: () => Navigator.of(context).pop('walkin'),
          semanticLabel: widget.walkIn,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
            child: Text(widget.walkIn, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(AppTokens.s16),
                  child: Text('No match', textAlign: TextAlign.center, style: AppType.sans(size: 13, color: t.inkMuted)),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: shown.length,
                  itemBuilder: (_, i) => TactilePressable(
                    onTap: () => Navigator.of(context).pop(shown[i]),
                    semanticLabel: shown[i].name,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12, vertical: AppTokens.s8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(shown[i].name, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                        if ((shown[i].phone ?? '').isNotEmpty)
                          Text(shown[i].phone!, style: AppType.mono(size: 12, weight: FontWeight.w500, color: t.inkMuted)),
                      ]),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}
