import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../design/app_tokens.dart';
import '../../../design/app_type.dart';
import '../../../design/components/components.dart';
import '../../../design/format.dart';
import '../../../design/naira_input_formatter.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import 'fuel_stock_math.dart';

class NewFuelInput {
  const NewFuelInput({required this.name, required this.category, required this.unit, required this.price, required this.cost, required this.stock});
  final String name, category, unit;
  final double price, cost, stock;
}

class StockUpdateInput {
  const StockUpdateInput({required this.add, required this.quantity, required this.price, required this.cost});
  final bool add;
  final double quantity, price, cost;
}

final _decimal = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
const _numKeys = TextInputType.numberWithOptions(decimal: true);

/// Shared button for both sheets.
class _Primary extends StatelessWidget {
  const _Primary({required this.label, required this.accent, required this.onTap});
  final String label;
  final Color accent;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return TactilePressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(AppTokens.rControl)),
        child: Text(label, style: AppType.sans(size: 15, weight: FontWeight.w800, color: t.onAccent)),
      ),
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({required this.title, required this.options, required this.value, required this.accent, required this.onChanged});
  final String title;
  final Map<String, String> options;
  final String value;
  final Color accent;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: AppType.sans(size: 12, weight: FontWeight.w700, color: t.inkMuted)),
      const SizedBox(height: AppTokens.s8),
      Wrap(spacing: AppTokens.s8, runSpacing: AppTokens.s8, children: [
        for (final e in options.entries) ManageChip(label: e.value, on: value == e.key, accent: accent, onTap: () => onChanged(e.key)),
      ]),
    ]);
  }
}

Future<NewFuelInput?> showNewFuelSheet(BuildContext context, {required Color accent}) =>
    showManageSheet<NewFuelInput>(context, title: 'Add fuel product', builder: (_) => _NewFuel(accent: accent));

class _NewFuel extends StatefulWidget {
  const _NewFuel({required this.accent});
  final Color accent;
  @override
  State<_NewFuel> createState() => _NewFuelState();
}

class _NewFuelState extends State<_NewFuel> {
  final _name = TextEditingController(), _price = TextEditingController(), _cost = TextEditingController(), _stock = TextEditingController();
  String _category = 'fuel';
  String _unit = 'L';

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _cost.dispose();
    _stock.dispose();
    super.dispose();
  }

  void _save() {
    final price = parseNaira(_price.text);
    final stock = double.tryParse(_stock.text.trim());
    final blocker = newFuelBlocker(name: _name.text, price: price, stock: stock);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    Navigator.pop(
      context,
      NewFuelInput(name: _name.text.trim(), category: _category, unit: _unit, price: price!, cost: parseNaira(_cost.text) ?? 0, stock: stock ?? 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ManageField(controller: _name, label: 'Product name', hint: 'e.g. Premium Motor Spirit', accent: widget.accent, autofocus: true),
        const SizedBox(height: AppTokens.s16),
        _Pick(title: 'Category', options: {for (final c in fuelCategories) c: fuelCategoryLabel(c)}, value: _category, accent: widget.accent, onChanged: (v) => setState(() => _category = v)),
        const SizedBox(height: AppTokens.s16),
        _Pick(title: 'Unit', options: fuelUnits, value: _unit, accent: widget.accent, onChanged: (v) => setState(() => _unit = v)),
        const SizedBox(height: AppTokens.s16),
        Row(children: [
          Expanded(child: ManageField(controller: _price, label: 'Selling price', prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _numKeys, inputFormatters: const [NairaInputFormatter()])),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: ManageField(controller: _cost, label: 'Cost price', prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _numKeys, inputFormatters: const [NairaInputFormatter()])),
        ]),
        const SizedBox(height: AppTokens.s12),
        ManageField(controller: _stock, label: 'Opening stock', suffixText: _unit, mono: true, accent: widget.accent, keyboardType: _numKeys, inputFormatters: _decimal, onSubmitted: (_) => _save()),
        const SizedBox(height: AppTokens.s16),
        _Primary(label: 'Save product', accent: widget.accent, onTap: _save),
      ]),
    );
  }
}

Future<StockUpdateInput?> showStockUpdateSheet(BuildContext context, {required Color accent, required String name, required double stock, required String unit, required double price, required double cost}) =>
    showManageSheet<StockUpdateInput>(
      context,
      title: 'Update $name',
      builder: (_) => _Update(accent: accent, stock: stock, unit: unit, price: price, cost: cost),
    );

class _Update extends StatefulWidget {
  const _Update({required this.accent, required this.stock, required this.unit, required this.price, required this.cost});
  final Color accent;
  final double stock, price, cost;
  final String unit;
  @override
  State<_Update> createState() => _UpdateState();
}

class _UpdateState extends State<_Update> {
  late final _qty = TextEditingController(text: '0');
  late final _price = TextEditingController(text: widget.price.toStringAsFixed(2));
  late final _cost = TextEditingController(text: widget.cost.toStringAsFixed(2));
  bool _add = true;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _cost.dispose();
    super.dispose();
  }

  double? get _q => double.tryParse(_qty.text.trim());

  void _save() {
    final blocker = fuelUpdateBlocker(quantity: _q);
    if (blocker != null) {
      notify(context, blocker, tone: IslandTone.warn);
      return;
    }
    Navigator.pop(context, StockUpdateInput(add: _add, quantity: _q!, price: parseNaira(_price.text) ?? widget.price, cost: parseNaira(_cost.text) ?? widget.cost));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final q = _q;
    final after = q == null || q < 0 ? null : nextFuelStock(current: widget.stock, entered: q, add: _add);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(AppTokens.s16, AppTokens.s8, AppTokens.s16, AppTokens.s16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: ManageChip(label: 'Add stock', on: _add, accent: widget.accent, icon: Icons.add_circle_outline, onTap: () => setState(() => _add = true))),
          Expanded(child: ManageChip(label: 'Set stock', on: !_add, accent: widget.accent, icon: Icons.edit_outlined, onTap: () => setState(() => _add = false))),
        ]),
        const SizedBox(height: AppTokens.s12),
        ManageField(
          controller: _qty,
          label: _add ? 'Quantity to add' : 'New stock quantity',
          hint: 'Current stock: ${widget.stock.toStringAsFixed(2)}',
          suffixText: widget.unit,
          mono: true,
          accent: widget.accent,
          autofocus: true,
          keyboardType: _numKeys,
          inputFormatters: _decimal,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppTokens.s8),
        Text(
          after == null ? 'Current stock: ${widget.stock.toStringAsFixed(2)} ${widget.unit}' : 'Stock after: ${after.toStringAsFixed(2)} ${widget.unit}',
          style: AppType.sans(size: 12, color: t.inkMuted),
        ),
        const SizedBox(height: AppTokens.s12),
        Row(children: [
          Expanded(child: ManageField(controller: _price, label: 'Selling price', prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _numKeys, inputFormatters: const [NairaInputFormatter()])),
          const SizedBox(width: AppTokens.s8),
          Expanded(child: ManageField(controller: _cost, label: 'Cost price', prefixText: '₦', mono: true, accent: widget.accent, keyboardType: _numKeys, inputFormatters: const [NairaInputFormatter()], onSubmitted: (_) => _save())),
        ]),
        const SizedBox(height: AppTokens.s16),
        _Primary(label: 'Update stock', accent: widget.accent, onTap: _save),
      ]),
    );
  }
}
