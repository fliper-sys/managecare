import 'package:flutter/material.dart';

import '../../design/components/components.dart';
import '../../design/format.dart';
import '../../design/naira_input_formatter.dart';
import 'cart_models.dart';

/// Lets the cashier change one line's unit price. Typing groups thousands as
/// they go (45,000 or 1,250.50). "Use list price" removes a custom price.
/// Used from both the catalogue and the checkout sheet.
Future<void> showPriceEditor(BuildContext context, CartState cart, CartLine line) async {
  final list = (line.mode == PriceMode.wholesale && line.item.hasWholesale) ? line.item.wholesalePrice! : line.item.price;
  final seed = line.unitPrice.toStringAsFixed(line.unitPrice % 1 == 0 ? 0 : 2);
  final c = TextEditingController(
    text: const NairaInputFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: seed)).text,
  );
  final choice = await showManageDialog<String>(
    context,
    title: 'Price for ${line.item.name}',
    message: 'List price ${formatNairaPrecise(list)}',
    body: Builder(
      builder: (ctx) => ManageField(
        controller: c,
        autofocus: true,
        mono: true,
        prefixText: '₦ ',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: const [NairaInputFormatter()],
        onSubmitted: (_) => Navigator.of(ctx).pop('save'),
      ),
    ),
    actions: [
      const DialogAction('Save price', 'save', primary: true),
      if (line.overridden) const DialogAction('Use list price', 'reset'),
      const DialogAction('Cancel', 'cancel'),
    ],
  );
  final double? result = switch (choice) {
    'save' => parseNaira(c.text),
    'reset' => -1,
    _ => null,
  };
  // The dialog is still animating out; dispose after it has gone.
  Future<void>.delayed(const Duration(milliseconds: 500), c.dispose);
  if (result == null) return;
  cart.setOverride(line.item.id, result < 0 ? null : result);
}
