import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/inventory_utils.dart';
import '../../../design/ambient_background.dart';
import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/retail_provider.dart';
import '../../../services/barcode_service.dart';
import '../../../services/email_service.dart';
import '../../../shared_features/active_profile.dart';
import '../../../shared_features/session/tenant_scope.dart';
import 'product_form_math.dart';

/// Add (no [product]) or edit a retail or bakery product on v2. Saves through
/// `RetailProvider.addProduct / updateProduct` exactly like the old
/// `AddProductScreen`, with the same fields: price, cost, wholesale,
/// distributor price and discount, sale unit, expiry, batch, image, barcode.
class RetailProductFormScreen extends StatelessWidget {
  const RetailProductFormScreen({super.key, this.product});
  final Product? product;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('Please select a business first')));
    return TenantScope(tenantId: id, child: _Body(product: product));
  }
}

class _Body extends StatefulWidget {
  const _Body({this.product});
  final Product? product;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _c = <String, TextEditingController>{};
  final _errors = <String, String>{};
  late String _unit;
  late String _saleUnit;
  String? _storeId;
  String? _imageUrl;
  DateTime? _expiry;
  bool _saving = false;
  bool _uploading = false;

  bool get _edit => widget.product != null;
  TextEditingController ctl(String k) => _c.putIfAbsent(k, () => TextEditingController());

  String get _type => context.read<BusinessProvider>().currentBusiness?.businessType ?? '';
  bool get _bakery => isBakeryType(_type);
  bool get _storeRequired => requiresStore(_type);

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    String n(double? v) => v == null ? '' : '$v';
    ctl('name').text = p?.name ?? '';
    ctl('category').text = p?.category ?? '';
    ctl('price').text = p == null ? '' : '${p.price}';
    ctl('cost').text = p == null ? '' : '${p.cost}';
    ctl('wholesale').text = n(p?.wholesalePrice);
    ctl('distributor').text = n(p?.distributorPrice);
    ctl('discount').text = (p == null || p.distributorDiscountPercent == 0) ? '' : '${p.distributorDiscountPercent}';
    ctl('stock').text = p == null ? '' : '${p.stock}';
    ctl('barcode').text = p?.barcode ?? '';
    ctl('emoji').text = p?.emoji ?? '📦';
    ctl('multiplier').text = p == null ? '1' : '${p.resolvedSaleUnitMultiplier}';
    ctl('batch').text = p?.batchLabel ?? '';
    _imageUrl = p?.imageUrl;
    _unit = canonicalizeInventoryUnit(p?.unit);
    _saleUnit = canonicalizeInventoryUnit(p?.resolvedSaleUnit);
    _expiry = p?.expiryDate;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _pickBakeryCategory(String cat) {
    final f = bakeryFill(cat, DateTime.now(), ctl('batch').text);
    setState(() {
      ctl('category').text = cat;
      _unit = f.unit;
      _saleUnit = f.unit;
      _expiry = f.expiry;
      ctl('batch').text = f.batch;
    });
  }

  Future<void> _scan() async {
    try {
      final code = await BarcodeService().scanBarcode(context);
      if (code != null && code.isNotEmpty && mounted) {
        setState(() => ctl('barcode').text = code);
        notify(context, 'Barcode scanned', subtitle: code, badge: 'SCAN');
      }
    } catch (e) {
      if (mounted) notify(context, 'Barcode scan failed', subtitle: '$e', tone: IslandTone.warn);
    }
  }

  Future<void> _pickImage() async {
    if (_uploading) return;
    if (_imageUrl != null && _imageUrl!.isNotEmpty) {
      var change = false;
      await _choose('Product image', const ['Change image', 'Remove image'], null, (v) {
        if (v == 'Remove image') {
          setState(() => _imageUrl = null);
        } else {
          change = true;
        }
      });
      if (!change) return;
    }
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80);
      if (x == null) return;
      final bytes = await x.readAsBytes();
      setState(() => _uploading = true);
      final url = await EmailService().uploadBytes(bytes, x.name);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        if (url != null) _imageUrl = url;
      });
      notify(context, url != null ? 'Image uploaded' : 'Upload failed', tone: url != null ? IslandTone.ok : IslandTone.warn);
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        notify(context, 'Upload error', subtitle: '$e', tone: IslandTone.warn);
      }
    }
  }

  Future<void> _pickExpiry() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _expiry ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (d != null && mounted) setState(() => _expiry = d);
  }

  Future<void> _choose(String title, List<String> options, String? current, void Function(String) onPick, {String Function(String)? label}) async {
    final picked = await showManageSheet<String>(
      context,
      title: title,
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in options)
            TactilePressable(
              onTap: () => Navigator.of(ctx).pop(o),
              semanticLabel: label?.call(o) ?? o,
              child: SizedBox(height: 52, child: Row(children: [
                Expanded(child: Text(label?.call(o) ?? o, style: AppType.sans(size: 15, weight: o == current ? FontWeight.w800 : FontWeight.w600, color: t.ink))),
                if (o == current) Icon(Icons.check_rounded, color: t.success),
              ])),
            ),
        ]);
      },
    );
    if (picked != null && mounted) onPick(picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final retail = context.read<RetailProvider>();
    final business = context.read<BusinessProvider>();

    if (_storeRequired && retail.stores.isEmpty) {
      final go = await showManageDialog<bool>(
        context,
        title: 'No store available',
        message: 'You must create a store before adding products. Create one now?',
        actions: const [DialogAction('Cancel', false), DialogAction('Create store', true, primary: true)],
      );
      if (go == true && mounted) Navigator.of(context).pushNamed('/retail/stores');
      return;
    }

    final errs = validateProduct(
      name: ctl('name').text,
      price: ctl('price').text,
      stock: ctl('stock').text,
      cost: ctl('cost').text,
      wholesale: ctl('wholesale').text,
      distributor: ctl('distributor').text,
      discount: ctl('discount').text,
      multiplier: ctl('multiplier').text,
      storeRequired: _storeRequired,
      storeChosen: (_storeId ?? '').isNotEmpty,
    );
    if (errs.isNotEmpty) {
      setState(() => _errors
        ..clear()
        ..addAll(errs));
      notify(context, errs.values.first, tone: IslandTone.warn);
      return;
    }

    if (!_edit && !business.isWithinLimit('products', retail.products.length)) {
      await showManageDialog<bool>(context, title: 'Product limit reached', message: business.getLimitReachedMessage('products'), actions: const [DialogAction('Close', true, primary: true)]);
      return;
    }

    setState(() => _saving = true);
    try {
      final category = ctl('category').text.trim();
      final product = Product(
        id: widget.product?.id ?? '',
        name: ctl('name').text.trim(),
        price: parseNumber(ctl('price').text)!,
        cost: parseNumber(ctl('cost').text) ?? 0.0,
        wholesalePrice: parseNumber(ctl('wholesale').text),
        distributorPrice: parseNumber(ctl('distributor').text),
        distributorDiscountPercent: parseNumber(ctl('discount').text) ?? 0.0,
        stock: parseNumber(ctl('stock').text)!,
        category: category.isEmpty ? 'Uncategorized' : category,
        barcode: ctl('barcode').text.trim().isEmpty ? null : ctl('barcode').text.trim(),
        emoji: ctl('emoji').text.trim().isEmpty ? '📦' : ctl('emoji').text.trim(),
        imageUrl: _imageUrl,
        unit: _unit,
        saleUnit: _saleUnit,
        saleUnitMultiplier: parseNumber(ctl('multiplier').text) ?? 1.0,
        trackExpiry: _bakery || _expiry != null,
        expiryDate: _expiry,
        batchLabel: ctl('batch').text.trim(),
        shelfLifeDays: bakeryShelfLife[category],
      );
      if (_edit) {
        await retail.updateProduct(widget.product!.id, product, storeId: _storeId);
      } else {
        await retail.addProduct(product, storeId: _storeId);
      }
      if (!mounted) return;
      notify(context, _edit ? 'Product updated' : 'Product added', subtitle: product.name, badge: 'SAVED');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) notify(context, 'Could not save product', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final retail = context.watch<RetailProvider>();
    final noun = _bakery ? 'bakery item' : 'product';
    final title = _edit ? 'Edit $noun' : 'Add $noun';
    final storeSupported = _storeRequired || _bakery;
    final stores = retail.stores;
    final storeName = stores.where((s) => s.id == _storeId).map((s) => s.name).firstOrNull;

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
        maxContentWidth: 720,
        child: SafeArea(
          child: Stack(children: [
            Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppTokens.s4, AppTokens.s4, AppTokens.s8, 0),
                child: Row(children: [
                  ManageIconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back_rounded, color: t.ink), onPressed: () => Navigator.of(context).maybePop()),
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 20, weight: FontWeight.w800, color: t.ink))),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 120),
                  children: [
                    _imageTile(t, accent),
                    _section(t, 'Basic information'),
                    _field('name', 'Product name *', accent),
                    _field('category', 'Category', accent),
                    if (_bakery)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s8),
                        child: Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
                          for (final c in bakeryShelfLife.keys) ManageChip(label: c, on: ctl('category').text == c, accent: accent, onTap: () => _pickBakeryCategory(c)),
                        ]),
                      ),
                    if (storeSupported) _storeRow(t, stores, storeName),
                    _field('emoji', 'Emoji or icon', accent),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _field('barcode', 'Barcode (optional)', accent, mono: true)),
                      Padding(padding: const EdgeInsets.only(top: 4, left: AppTokens.s4), child: ManageIconButton(tooltip: 'Scan barcode', icon: Icon(Icons.qr_code_scanner_rounded, color: t.ink), onPressed: _scan)),
                    ]),
                    _section(t, 'Pricing'),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _field('price', 'Price (₦) *', accent, mono: true, number: true, prefix: '₦')),
                      const SizedBox(width: AppTokens.s8),
                      Expanded(child: _field('cost', 'Cost (₦)', accent, mono: true, number: true, prefix: '₦')),
                    ]),
                    _field('wholesale', 'Wholesale price (optional)', accent, mono: true, number: true, prefix: '₦'),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _field('distributor', 'Distributor price', accent, mono: true, number: true, prefix: '₦')),
                      const SizedBox(width: AppTokens.s8),
                      Expanded(child: _field('discount', 'Distributor discount %', accent, mono: true, number: true)),
                    ]),
                    _section(t, 'Units and stock'),
                    _pickerRow(t, 'Primary sale unit', inventoryUnitLabel(_saleUnit), () => _choose('Primary sale unit', getInventoryUnitOptions(selectedUnit: _saleUnit), _saleUnit, (v) => setState(() => _saleUnit = canonicalizeInventoryUnit(v)), label: inventoryUnitLabel)),
                    _field('multiplier', 'Inventory units per sale unit', accent, mono: true, number: true),
                    _pickerRow(t, 'Inventory unit', inventoryUnitLabel(_unit), () => _choose('Inventory unit', getInventoryUnitOptions(selectedUnit: _unit), _unit, (v) {
                          final prev = _unit;
                          final next = canonicalizeInventoryUnit(v);
                          setState(() {
                            _unit = next;
                            if (_saleUnit == prev || _saleUnit.trim().isEmpty) _saleUnit = next;
                          });
                        }, label: inventoryUnitLabel)),
                    _field('stock', 'Stock quantity *', accent, mono: true, number: true),
                    if (_bakery || _expiry != null || _edit) ...[
                      _section(t, _bakery ? 'Freshness' : 'Expiry'),
                      _field('batch', 'Batch label (optional)', accent),
                      ManageCard(
                        onTap: _pickExpiry,
                        semanticLabel: 'Choose expiry date',
                        child: Row(children: [
                          Icon(Icons.calendar_today_outlined, color: accent, size: 20),
                          const SizedBox(width: AppTokens.s12),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_bakery ? 'Best-before / expiry date' : 'Expiry date', style: AppType.sans(size: 12, color: t.inkMuted)),
                            Text(_expiry == null ? 'Select date' : '${_expiry!.day}/${_expiry!.month}/${_expiry!.year}', style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                          ])),
                          if (_expiry != null && !_bakery) TactilePressable(onTap: () => setState(() => _expiry = null), semanticLabel: 'Clear expiry date', child: Padding(padding: const EdgeInsets.all(AppTokens.s8), child: Text('Clear', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.danger)))),
                        ]),
                      ),
                    ] else ...[
                      const SizedBox(height: AppTokens.s8),
                      Align(alignment: Alignment.centerLeft, child: ManageChip(label: 'Track expiry date', on: false, accent: accent, icon: Icons.event_outlined, onTap: _pickExpiry)),
                    ],
                  ],
                ),
              ),
            ]),
            Positioned(
              left: AppTokens.s16,
              right: AppTokens.s16,
              bottom: AppTokens.s12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: TactilePressable(
                    onTap: _saving ? null : _save,
                    semanticLabel: _edit ? 'Update product' : 'Add product',
                    child: Container(
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _saving ? t.line : accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                      child: _saving ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.ink)) : Text(_edit ? 'Update product' : 'Add product', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _storeRow(AppTokens t, List<dynamic> stores, String? name) {
    if (stores.isEmpty) {
      return _pickerRow(t, 'Store', _storeRequired ? 'No store yet: tap to create' : 'No store (optional)', () => Navigator.of(context).pushNamed('/retail/stores'));
    }
    final err = _errors['store'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _pickerRow(t, _storeRequired ? 'Store *' : 'Store', name ?? 'Select a store', () => _choose('Store', [for (final s in stores) s.name as String], name, (n) => setState(() {
            _storeId = stores.firstWhere((s) => s.name == n).id as String;
            _errors.remove('store');
          }))),
      if (err != null) Padding(padding: const EdgeInsets.only(left: 4, bottom: AppTokens.s8), child: Text(err, style: AppType.sans(size: 12, color: t.danger))),
    ]);
  }

  Widget _section(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(top: AppTokens.s16, bottom: AppTokens.s8),
        child: Semantics(header: true, child: Text(text, style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
      );

  Widget _field(String key, String label, Color accent, {bool mono = false, bool number = false, String? prefix}) {
    final t = AppTokens.of(context);
    final err = _errors[key];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(
          controller: ctl(key),
          label: label,
          prefixText: prefix,
          mono: mono,
          accent: accent,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))] : null,
          onChanged: (_) {
            if (_errors.remove(key) != null) setState(() {});
          },
        ),
        if (err != null) Padding(padding: const EdgeInsets.only(top: 4, left: 4), child: Text(err, style: AppType.sans(size: 12, color: t.danger))),
      ]),
    );
  }

  Widget _pickerRow(AppTokens t, String label, String value, VoidCallback? onTap) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s8),
        child: ManageCard(
          onTap: onTap,
          semanticLabel: '$label: $value',
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16, vertical: AppTokens.s12),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: AppType.sans(size: 12, color: t.inkMuted)),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
            ])),
            if (onTap != null) Icon(Icons.unfold_more_rounded, color: t.inkMuted, size: 20),
          ]),
        ),
      );

  Widget _imageTile(AppTokens t, Color accent) {
    final url = _imageUrl;
    return TactilePressable(
      onTap: _pickImage,
      semanticLabel: 'Product image',
      child: Container(
        height: 132,
        decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rCard), border: Border.all(color: t.line)),
        clipBehavior: Clip.antiAlias,
        child: _uploading
            ? const Center(child: CircularProgressIndicator())
            : (url != null && url.isNotEmpty)
                ? Image.network(url, fit: BoxFit.cover, width: double.infinity, cacheWidth: 600, errorBuilder: (_, __, ___) => _imageHint(t, accent))
                : _imageHint(t, accent),
      ),
    );
  }

  Widget _imageHint(AppTokens t, Color accent) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.add_photo_alternate_outlined, size: 36, color: accent),
        const SizedBox(height: AppTokens.s4),
        Text('Add product image', style: AppType.sans(size: 14, weight: FontWeight.w700, color: t.ink)),
        Text('Tap to upload', style: AppType.sans(size: 12, color: t.inkMuted)),
      ]);
}
