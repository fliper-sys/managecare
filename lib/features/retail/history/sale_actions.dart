import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../presentation/shared/printing_action_sheet.dart';
import '../../../providers/business_provider.dart';
import '../../../services/thermal_printing_service.dart';

/// Opens the existing print and share sheet for a sale, building the receipt
/// text the same way the old history screen did. Shared by the history list
/// and the sale detail screen.
Future<void> showSaleReceiptSheet(BuildContext context, Map<String, dynamic> sale, {required double amount}) async {
  final business = context.read<BusinessProvider>().currentBusiness;
  final name = business?.name ?? 'My Business';
  final items = [
    for (final raw in (sale['items'] as List?) ?? const [])
      if (raw is Map)
        {
          'name': raw['productName'] ?? raw['product_name'] ?? raw['name'] ?? 'Item',
          'quantity': raw['quantity'] ?? raw['qty'] ?? 1,
          'price': raw['price'] ?? raw['unitPrice'] ?? raw['unit_price'] ?? 0,
          'unit': raw['unit'] ?? raw['saleUnit'] ?? 'pcs',
          'pricingMode': raw['pricingMode'] ?? raw['priceType'],
        },
  ];
  final ref = sale['referenceId']?.toString() ?? sale['id']?.toString();
  final text = ThermalPrintingService.createCompleteReceipt(
    businessName: name,
    paperWidth: 58,
    items: items,
    totalAmount: amount,
    paymentMethod: sale['paymentMethod'] ?? sale['payment_method'] ?? 'Cash',
    orderId: ref,
    customerName: sale['customerName']?.toString() ?? sale['customer']?.toString(),
  );
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: PrintingActionSheet(receiptText: text, businessName: name, orderId: ref, saleData: sale),
    ),
  );
}
