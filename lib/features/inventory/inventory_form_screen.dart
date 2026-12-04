import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/utils/inventory_utils.dart';
import '../../data/models/inventory_model.dart';
import '../../data/repositories/inventory_repository_supabase.dart';
import '../../design/ambient_background.dart';
import '../../design/app_tokens.dart';
import '../../design/app_type.dart';
import '../../design/components/components.dart';
import '../../design/notify.dart';
import '../../design/status_island.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../providers/retail_provider.dart';
import '../../services/barcode_service.dart';
import '../../services/email_service.dart';
import '../../services/managecare_api_client.dart';
import '../../shared_features/active_profile.dart';
import '../../shared_features/session/tenant_scope.dart';
import 'inventory_form_math.dart';
import 'inventory_list_math.dart' show isBakeryType;

/// Add (no [inventoryId]) or edit a product, on v2. One form for both; the
/// payloads, validation and history entries match the old screens (see
/// `inventory_form_math.dart`).
class InventoryFormScreen extends StatelessWidget {
  const InventoryFormScreen({super.key, this.inventoryId, this.ingredientOnlyMode = false});
  final String? inventoryId;
  final bool ingredientOnlyMode;

  @override
  Widget build(BuildContext context) {
    final id = context.select<BusinessProvider, String?>((p) => p.currentBusiness?.id);
    if (id == null || id.isEmpty) return const Scaffold(body: Center(child: Text('Please select a business first')));
    return TenantScope(tenantId: id, child: _Body(businessId: id, inventoryId: inventoryId, ingredientOnly: ingredientOnlyMode));
  }
}

const _addUnits = ['pcs', 'kg', 'g', 'bag', 'tray', 'box', 'pack', 'crate', 'dozen', 'set', 'ltr', 'ton'];

class _Body extends StatefulWidget {
  const _Body({required this.businessId, this.inventoryId, required this.ingredientOnly});
  final String businessId;
  final String? inventoryId;
  final bool ingredientOnly;
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  final _repo = InventoryRepositorySupabase();
  final _c = <String, TextEditingController>{};
  final _errors = <String, String>{};
  String _category = 'Electronics';
  String _unit = 'pcs';
  String? _saleUnit;
  String? _storeId;
  DateTime? _expiry;
  bool _trackExpiry = false;
  bool _loading = false;
  bool _saving = false;
  bool _uploading = false;
  String? _loadError;
  String? _imageUrl;
  Map<String, dynamic>? _original;
  List<String> _names = const [];

  bool get _edit => widget.inventoryId != null;
  bool get _ingredient => widget.ingredientOnly || _category == 'Ingredient';
  bool get _bakery => isBakeryType(context.read<BusinessProvider>().currentBusiness?.businessType?.toString().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''));

  TextEditingController ctl(String k, [String text = '']) => _c.putIfAbsent(k, () => TextEditingController(text: text));

  @override
  void initState() {
    super.initState();
    for (final k in ['name', 'sku', 'barcode', 'description', 'price', 'cost', 'quantity', 'minStock', 'emoji', 'bag', 'wholesale', 'multiplier', 'imageUrl', 'batch']) {
      ctl(k);
    }
    ctl('emoji').text = _edit ? '' : '📦';
    ctl('bag').text = _edit ? '0' : '50';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_edit) {
        _loadExisting();
        return;
      }
      _loadNames();
      if (widget.ingredientOnly) {
        setState(() {
          _category = 'Ingredient';
          _unit = 'kg';
          _trackExpiry = false;
          _expiry = null;
          ctl('minStock').text = '10';
        });
      } else if (_bakery) {
        setState(() {
          _category = 'Bread';
          _unit = 'pcs';
          _trackExpiry = true;
          _expiry = DateTime.now().add(const Duration(days: 2));
          ctl('minStock').text = '10';
        });
      }
    });
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadNames() async {
    try {
      final items = await _repo.getInventory(widget.businessId);
      final names = {
        for (final r in items)
          if (((Map<String, dynamic>.from(r as Map))['name'] as String?)?.trim().isNotEmpty == true) ((Map<String, dynamic>.from(r))['name'] as String).trim(),
      }.toList()
        ..sort();
      if (mounted) setState(() => _names = names);
    } catch (_) {
      // Suggestions are optional.
    }
  }

  Future<void> _loadExisting() async {
    setState(() => _loading = true);
    try {
      dynamic response;
      try {
        response = await ManagecareApiClient.instance.get('/api/inventory/${widget.businessId}/${widget.inventoryId}');
      } catch (_) {
        response = null;
      }
      if (response == null) {
        if (mounted) {
          setState(() {
            _loadError = 'Inventory item not found';
            _loading = false;
          });
        }
        return;
      }
      final pg = Map<String, dynamic>.from(response as Map);
      final meta = pg['metadata'] is Map ? Map<String, dynamic>.from(pg['metadata'] as Map) : <String, dynamic>{};
      final raw = <String, dynamic>{
        'id': pg['id'],
        'businessId': pg['business_id'],
        'name': pg['name'],
        'sku': pg['sku'],
        'category': pg['category'],
        'quantity': pg['quantity'],
        'reorderLevel': pg['min_stock_level'],
        'unitPrice': pg['unit_price'],
        'unit': pg['unit'],
        'expiryDate': pg['expiry_date'],
        'createdAt': pg['created_at'],
        'updatedAt': pg['updated_at'],
        'cost': pg['cost_price'],
        'barcode': pg['barcode'],
        ...meta,
      };
      final m = InventoryModel.fromJson(raw);
      _original = Map<String, dynamic>.from(raw);
      double d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      if (!mounted) return;
      setState(() {
        ctl('name').text = m.name;
        ctl('sku').text = m.sku;
        _category = m.category;
        ctl('category').text = m.category;
        ctl('quantity').text = m.quantity.toString();
        final minV = raw['minStock'] ?? raw['reorderLevel'] ?? 0;
        ctl('minStock').text = '$minV';
        ctl('reorder').text = '${raw['reorderLevel'] ?? minV}';
        ctl('price').text = d(raw['price'] ?? raw['sellingPrice'] ?? m.unitPrice).toString();
        _unit = canonicalizeInventoryUnit(m.unit);
        _saleUnit = (raw['saleUnit'] as String?)?.isNotEmpty == true ? canonicalizeInventoryUnit(raw['saleUnit'] as String) : null;
        ctl('multiplier').text = '${raw['saleUnitMultiplier'] ?? 1.0}';
        _expiry = m.expiryDate;
        ctl('cost').text = d(raw['cost'] ?? raw['costPrice'] ?? 0).toStringAsFixed(2);
        ctl('wholesale').text = d(raw['wholesalePrice'] ?? 0).toStringAsFixed(2);
        ctl('barcode').text = '${raw['barcode'] ?? ''}';
        ctl('imageUrl').text = '${raw['imageUrl'] ?? ''}';
        ctl('emoji').text = '${raw['emoji'] ?? ''}';
        ctl('batch').text = '${raw['batchLabel'] ?? ''}';
        ctl('bag').text = '${raw['bagWeightKg'] ?? raw['bag_weight_kg'] ?? 0}';
        _trackExpiry = raw['trackExpiry'] == true;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = 'Failed to load inventory: $e';
          _loading = false;
        });
      }
    }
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
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 80);
      if (x == null) return;
      setState(() => _uploading = true);
      final url = await EmailService().uploadBytes(await x.readAsBytes(), x.name);
      if (!mounted) return;
      setState(() {
        _uploading = false;
        if (url != null) {
          _imageUrl = url;
          ctl('imageUrl').text = url;
        }
      });
      notify(context, url != null ? 'Image uploaded' : 'Upload failed', tone: url != null ? IslandTone.ok : IslandTone.warn);
    } catch (_) {
      if (mounted) {
        setState(() => _uploading = false);
        notify(context, 'Upload error', tone: IslandTone.warn);
      }
    }
  }

  Future<void> _pickExpiry() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _edit ? (_expiry ?? DateTime.now()) : DateTime.now().add(const Duration(days: 365)),
      firstDate: _edit ? DateTime(2000) : DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (d != null && mounted) setState(() => _expiry = d);
  }

  Future<void> _choose(String title, List<String> options, String? current, void Function(String) onPick) async {
    final picked = await showManageSheet<String>(
      context,
      title: title,
      builder: (ctx) {
        final t = AppTokens.of(ctx);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (final o in options)
            TactilePressable(
              onTap: () => Navigator.of(ctx).pop(o),
              semanticLabel: o,
              child: SizedBox(height: 52, child: Row(children: [
                Expanded(child: Text(o, style: AppType.sans(size: 15, weight: o == current ? FontWeight.w800 : FontWeight.w600, color: t.ink))),
                if (o == current) Icon(Icons.check_rounded, color: t.success),
              ])),
            ),
        ]);
      },
    );
    if (picked != null && mounted) onPick(picked);
  }

  bool _validate() {
    final e = <String, String>{};
    void put(String k, String? m) {
      if (m != null) e[k] = m;
    }

    put('name', requiredText(ctl('name').text, _ingredient ? 'Please enter ingredient name' : (_edit ? 'Product name is required' : 'Please enter product name')));
    if (_edit) put('sku', requiredText(ctl('sku').text, 'SKU is required'));
    put('quantity', requiredNumber(ctl('quantity').text, _edit ? 'Quantity is required' : 'Required'));
    if (_edit || !_ingredient) put('price', requiredAmount(ctl('price').text, required: _edit ? 'Selling price is required' : 'Required'));
    if (_edit) {
      put('wholesale', optionalAmount(ctl('wholesale').text));
      put('multiplier', multiplierError(ctl('multiplier').text));
      put('cost', optionalAmount(ctl('cost').text));
      put('minStock', optionalNumber(ctl('minStock').text));
      put('reorder', optionalNumber(ctl('reorder').text));
    }
    if (_unit == 'bag') put('bag', optionalNumber(ctl('bag').text) == null ? null : 'Enter a valid number');
    setState(() {
      _errors
        ..clear()
        ..addAll(e);
    });
    return e.isEmpty;
  }

  Future<void> _save() async {
    if (_saving || !_validate()) return;
    setState(() => _saving = true);
    try {
      if (_edit) {
        await _saveEdit();
      } else {
        await _saveAdd();
      }
    } catch (e) {
      if (mounted) notify(context, 'Could not save', subtitle: '$e', tone: IslandTone.warn);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAdd() async {
    final payload = addPayload(NewProduct(
      businessId: widget.businessId,
      storeId: _storeId,
      name: ctl('name').text,
      sku: ctl('sku').text,
      barcode: ctl('barcode').text,
      description: ctl('description').text,
      category: _category,
      price: ctl('price').text,
      cost: ctl('cost').text,
      quantity: ctl('quantity').text,
      unit: _unit,
      minStock: ctl('minStock').text,
      expiry: _expiry,
      trackExpiry: _trackExpiry,
      emoji: ctl('emoji').text,
      bagWeight: ctl('bag').text,
      bakery: _bakery,
      batchStamp: DateTime.now().millisecondsSinceEpoch,
      imageUrl: _imageUrl,
    ));
    final result = await _repo.addInventory(payload);
    try {
      final user = context.read<AuthProvider>().currentUser;
      final id = result is Map<String, dynamic> ? result['id'] as String? : null;
      if (id != null) {
        await _repo.addHistoryEntry(widget.businessId, id, {
          'action': 'created',
          'performedBy': user?.id ?? 'system',
          'performedByName': user?.fullName ?? user?.email ?? 'system',
          'details': {'name': payload['name'], 'sku': payload['sku'], 'quantity': payload['quantity'], 'price': payload['price']},
        });
      }
    } catch (_) {
      // Creation log is best effort, as before.
    }
    if (!mounted) return;
    final sku = result is Map<String, dynamic> ? result['sku'] as String? : null;
    notify(context, 'Product added', subtitle: sku != null ? 'SKU: $sku' : '', badge: 'SAVED');
    Navigator.pop(context, true);
  }

  Future<void> _saveEdit() async {
    final updated = editPayload(EditedProduct(
      businessId: widget.businessId,
      name: ctl('name').text,
      sku: ctl('sku').text,
      category: ctl('category').text,
      quantity: ctl('quantity').text,
      minStock: ctl('minStock').text,
      reorderLevel: ctl('reorder').text,
      price: ctl('price').text,
      cost: ctl('cost').text,
      unit: _unit,
      barcode: ctl('barcode').text,
      expiry: _expiry,
      wholesale: ctl('wholesale').text,
      saleUnit: _saleUnit,
      multiplier: ctl('multiplier').text,
      bagWeight: ctl('bag').text,
      imageUrl: ctl('imageUrl').text,
      emoji: ctl('emoji').text,
      batchLabel: ctl('batch').text,
      trackExpiry: _trackExpiry,
    ));
    await _repo.updateInventory(widget.inventoryId!, updated);
    try {
      final user = context.read<AuthProvider>().currentUser;
      final changes = diffChanges(_original, updated);
      await _repo.addHistoryEntry(widget.businessId, widget.inventoryId!, {
        'action': 'updated',
        'performedBy': user?.id ?? '',
        'performedByName': user?.fullName ?? user?.email ?? '',
        'changes': changes,
        'details': 'Updated fields: ${changes.keys.join(', ')}',
      });
    } catch (_) {
      // History is best effort, as before.
    }
    if (!mounted) return;
    notify(context, 'Inventory updated', badge: 'SAVED');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final accent = activeProfile(context).accent;
    final noun = _ingredient ? 'ingredient' : 'product';
    final title = _edit ? 'Edit inventory' : 'Add $noun';

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_loadError != null) {
      body = Center(child: Padding(padding: const EdgeInsets.all(AppTokens.s24), child: Text(_loadError!, textAlign: TextAlign.center, style: AppType.sans(size: 14, color: t.inkMuted))));
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, 120),
        children: [
          _imageTile(t, accent),
          _section(t, 'Basic information'),
          _field('name', _ingredient ? 'Ingredient name *' : 'Product name *', accent, caps: true, onChanged: (_) => setState(() {})),
          _suggestions(t, accent),
          _field('sku', _edit ? 'SKU *' : 'SKU (auto-generated if blank)', accent, mono: true),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _field('barcode', 'Barcode', accent, mono: true)),
            Padding(padding: const EdgeInsets.only(top: 4, left: AppTokens.s4), child: ManageIconButton(tooltip: 'Scan barcode', icon: Icon(Icons.qr_code_scanner_rounded, color: t.ink), onPressed: _scan)),
          ]),
          if (!_edit) _field('description', 'Description', accent),
          if (_edit)
            _field('category', 'Category', accent, onChanged: (v) => _category = v)
          else if (widget.ingredientOnly)
            _pickerRow(t, 'Category', 'Ingredient', null)
          else
            _pickerRow(t, 'Category', _category, () => _choose('Category', inventoryCategories, _category, (v) {
                  if (_bakery && bakeryShelfLifeDays(v) != null) {
                    final d = bakeryDefaults(v, DateTime.now());
                    setState(() {
                      _category = v;
                      _unit = d.unit;
                      _trackExpiry = d.trackExpiry;
                      _expiry = d.expiry;
                      final e = ctl('emoji');
                      if (e.text.trim().isEmpty || e.text == '📦') e.text = d.emoji;
                    });
                  } else {
                    setState(() => _category = v);
                  }
                })),
          if (_bakery && !_edit) _note(t, 'Bakery mode: bread, pastry, cake, snacks, ingredients and packaging fill in a sensible unit, shelf life and expiry for you.'),
          if (!_edit) _storePicker(t),
          _field('emoji', 'Emoji or icon', accent),
          if (_edit) _field('batch', 'Batch label or code (optional)', accent),
          _section(t, 'Stock'),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _field('quantity', 'Quantity *', accent, mono: true, number: true)),
            const SizedBox(width: AppTokens.s8),
            Expanded(child: _pickerRow(t, 'Unit', _unit, () => _choose('Unit', _edit ? getInventoryUnitOptions(selectedUnit: _unit) : _addUnits, _unit, (v) => setState(() => _unit = v)))),
          ]),
          if (_unit == 'bag') _field('bag', 'Bag weight (kg)', accent, mono: true, number: true),
          _field('minStock', _edit ? 'Minimum stock' : 'Minimum stock level', accent, mono: true, number: true),
          if (_edit) _field('reorder', 'Reorder level', accent, mono: true, number: true),
          _section(t, 'Pricing'),
          if (_edit || !_ingredient) _field('price', 'Selling price (₦) *', accent, mono: true, number: true, prefix: '₦'),
          _field('cost', _edit ? 'Cost price (optional)' : 'Cost price (₦)', accent, mono: true, number: true, prefix: '₦'),
          if (_edit) ...[
            _field('wholesale', 'Wholesale price (optional)', accent, mono: true, number: true, prefix: '₦'),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _pickerRow(t, 'Sale unit', _saleUnit == null ? 'Same as unit' : _saleUnit!, () => _choose('Sale unit', getInventoryUnitOptions(selectedUnit: _saleUnit), _saleUnit, (v) => setState(() => _saleUnit = v)))),
              const SizedBox(width: AppTokens.s8),
              Expanded(child: _field('multiplier', 'Sale unit multiplier', accent, mono: true, number: true)),
            ]),
            _field('imageUrl', 'Image URL', accent),
          ],
          _section(t, 'Expiry'),
          ManageCard(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16, vertical: AppTokens.s4),
            child: Row(children: [
              Expanded(child: Text('Track expiry date', style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink))),
              Switch(value: _trackExpiry, activeColor: accent, onChanged: (v) => setState(() => _trackExpiry = v)),
            ]),
          ),
          if (_trackExpiry) ...[
            const SizedBox(height: AppTokens.s8),
            ManageCard(
              onTap: _pickExpiry,
              semanticLabel: 'Choose expiry date',
              child: Row(children: [
                Icon(Icons.calendar_today_outlined, color: accent, size: 20),
                const SizedBox(width: AppTokens.s12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Expiry date', style: AppType.sans(size: 12, color: t.inkMuted)),
                  Text(expiryLabel(_expiry), style: AppType.sans(size: 15, weight: FontWeight.w700, color: t.ink)),
                ])),
                if (_edit && _expiry != null) TactilePressable(onTap: () => setState(() => _expiry = null), semanticLabel: 'Clear expiry date', child: Padding(padding: const EdgeInsets.all(AppTokens.s8), child: Text('Clear', style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.danger)))),
              ]),
            ),
          ],
        ],
      );
    }

    return Scaffold(
      body: AmbientBackground(
        accent: accent,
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
              Expanded(child: body),
            ]),
            if (!_loading && _loadError == null)
              Positioned(
                left: AppTokens.s16,
                right: AppTokens.s16,
                bottom: AppTokens.s12,
                child: TactilePressable(
                  onTap: _saving ? null : _save,
                  semanticLabel: _edit ? 'Save changes' : 'Save $noun',
                  child: Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: _saving ? t.line : accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
                    child: _saving ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: t.ink)) : Text(_edit ? 'Save changes' : 'Save $noun', style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _section(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(top: AppTokens.s16, bottom: AppTokens.s8),
        child: Semantics(header: true, child: Text(text, style: AppType.sans(size: 13, weight: FontWeight.w800, color: t.ink))),
      );

  Widget _note(AppTokens t, String text) => Padding(
        padding: const EdgeInsets.only(bottom: AppTokens.s8),
        child: Container(
          padding: const EdgeInsets.all(AppTokens.s12),
          decoration: BoxDecoration(color: AppTokens.tint(t.warning, amount: 0.12), borderRadius: BorderRadius.circular(AppTokens.rRow)),
          child: Text(text, style: AppType.sans(size: 12, color: t.ink)),
        ),
      );

  Widget _field(String key, String label, Color accent, {bool mono = false, bool number = false, bool caps = false, String? prefix, ValueChanged<String>? onChanged}) {
    final t = AppTokens.of(context);
    final c = ctl(key);
    final err = _errors[key];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(
          controller: c,
          label: label,
          prefixText: prefix,
          mono: mono,
          accent: accent,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : (caps ? TextInputType.name : null),
          inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))] : null,
          onChanged: (v) {
            if (_errors.remove(key) != null) setState(() {});
            onChanged?.call(v);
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

  Widget _suggestions(AppTokens t, Color accent) {
    if (_edit) return const SizedBox.shrink();
    final q = ctl('name').text.trim().toLowerCase();
    if (q.isEmpty) return const SizedBox.shrink();
    final hits = _names.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(6).toList();
    if (hits.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s4, children: [
        for (final n in hits) ManageChip(label: n, on: false, accent: accent, onTap: () => setState(() => ctl('name').text = n)),
      ]),
    );
  }

  Widget _storePicker(AppTokens t) {
    final stores = context.watch<RetailProvider>().stores;
    if (stores.isEmpty) return const SizedBox.shrink();
    final current = stores.where((s) => s.id == _storeId).firstOrNull ?? stores.first;
    return _pickerRow(t, 'Store', current.name, () => _choose('Store', [for (final s in stores) s.name], current.name, (n) => setState(() => _storeId = stores.firstWhere((s) => s.name == n).id)));
  }

  Widget _imageTile(AppTokens t, Color accent) {
    final url = _imageUrl ?? (ctl('imageUrl').text.isNotEmpty ? ctl('imageUrl').text : null);
    return TactilePressable(
      onTap: _pickImage,
      semanticLabel: 'Add product image',
      child: Container(
        height: 132,
        decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(AppTokens.rCard), border: Border.all(color: t.line)),
        clipBehavior: Clip.antiAlias,
        child: _uploading
            ? const Center(child: CircularProgressIndicator())
            : url != null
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
