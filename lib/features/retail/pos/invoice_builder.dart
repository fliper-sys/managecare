import '../../../templates/catalogue_cart/cart_models.dart';

/// An invoice made from the open cart. Pure data, no providers, so it can be
/// tested on its own.
class InvoiceDraft {
  const InvoiceDraft({
    required this.number,
    required this.createdAt,
    required this.items,
    required this.subtotal,
    required this.tax,
    required this.taxPercent,
    required this.discount,
    required this.total,
  });

  final String number;
  final DateTime createdAt;

  /// Line maps in the shape `PdfInvoiceGenerator` and the saved invoice use.
  final List<Map<String, dynamic>> items;
  final double subtotal;
  final double tax;
  final double taxPercent;
  final double discount;
  final double total;

  /// Same format as the old sales screen: INV-<milliseconds>.
  static String numberAt(DateTime t) => 'INV-${t.millisecondsSinceEpoch}';

  /// Builds the draft from the cart as it stands, with the cashier's prices,
  /// per-line retail or wholesale pricing, tax percent and discount. (The old
  /// invoice always used tax 0 and discount 0.)
  factory InvoiceDraft.fromCart(CartState cart, {DateTime? now}) {
    final at = now ?? DateTime.now();
    return InvoiceDraft(
      number: numberAt(at),
      createdAt: at,
      items: [for (final l in cart.lines) lineMap(l)],
      subtotal: cart.subtotal,
      tax: cart.taxAmount,
      taxPercent: cart.taxPercent,
      discount: cart.discount,
      total: cart.total,
    );
  }

  /// One line, keyed like the old invoice items. A wholesale line is labelled
  /// with its unit, e.g. "Indomie (carton)".
  static Map<String, dynamic> lineMap(CartLine l) {
    final wholesale = l.mode == PriceMode.wholesale && l.item.hasWholesale;
    final saleUnit = wholesale && l.item.wholesaleUnit.isNotEmpty ? l.item.wholesaleUnit : l.item.unit;
    final label = saleUnit.isNotEmpty && saleUnit != l.item.unit ? '${l.item.name} ($saleUnit)' : l.item.name;
    return {
      'productId': l.item.id,
      'name': label,
      'menuItemName': label,
      'productName': l.item.name,
      'quantity': l.qty,
      'price': l.unitPrice,
      'unitPrice': l.unitPrice,
      'pricingMode': wholesale ? 'wholesale' : 'retail',
      'saleUnit': saleUnit,
      'inventoryUnit': l.item.unit,
      'saleUnitMultiplier': l.multiplier,
      'subtotal': l.total,
      'total': l.total,
      'specialInstructions': null,
      'selectedOptions': const [],
    };
  }
}
