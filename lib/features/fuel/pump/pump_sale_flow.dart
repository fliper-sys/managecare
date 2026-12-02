import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/receipt_utility.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../providers/connectivity_provider.dart';
import '../../../services/email_service.dart';
import '../../../services/notification_and_email_service.dart';
import '../../../services/receipt_manager.dart';
import '../../../services/web_email_receipt_service.dart';

double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// Builds the sale map the receipt and email code expect, from the backend's
/// answer to a fuel sale. Pure, so it can be tested. Mirrors what the old pump
/// screen built field for field.
Map<String, dynamic> buildFuelSaleMap({
  required Map<String, dynamic> res,
  required String productName,
  required String unit,
  required double unitPrice,
  required double quotedQty,
  required double quotedAmount,
  required String paymentMethod,
  required String workerName,
  required String? workerId,
  required String businessName,
  required String? businessAddress,
  required String? pumpId,
  required String? pumpNumber,
  required String? pumpName,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  final items = ((res['items'] as List?) ?? const []).map((item) {
    final map = item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
    final qty = map['quantity'] ?? map['qty'] ?? res['quantity'] ?? quotedQty;
    final price = map['unitPrice'] ?? map['price'] ?? unitPrice;
    final total = map['total'] ?? res['total'] ?? quotedAmount;
    return {
      ...map,
      'name': map['name'] ?? map['productName'] ?? productName,
      'productName': map['productName'] ?? map['name'] ?? productName,
      'quantity': qty,
      'qty': qty,
      'unit': map['unit'] ?? unit,
      'unitPrice': price,
      'price': price,
      'total': total,
    };
  }).toList();

  return {
    ...res,
    'id': res['id'] ?? res['orderId'] ?? 'SALE-${at.millisecondsSinceEpoch}',
    'orderId': res['orderId'] ?? res['id'],
    'referenceId': ReceiptUtility.generateReferenceId(businessName),
    'items': items,
    'subtotal': res['total'],
    'tax': 0.0,
    'taxRate': 0.0,
    'discount': 0.0,
    'total': res['total'],
    'totalAmount': res['total'],
    'paymentMethod': paymentMethod,
    'customerEmail': res['customerEmail'],
    'customerName': res['customerName'],
    'createdAt': res['createdAt'] ?? at,
    'cashier': workerName,
    'workerName': res['workerName'] ?? workerName,
    'createdBy': workerId,
    'workerId': res['workerId'] ?? workerId,
    'businessLocation': businessAddress,
    'pumpId': res['pumpId'] ?? pumpId,
    'pumpNumber': res['pumpNumber'] ?? pumpNumber,
    'pumpName': res['pumpName'] ?? pumpName,
    'category': res['category'] ?? 'Fuel',
    'status': res['status'] ?? 'completed',
    'saleStatus': res['saleStatus'] ?? 'completed',
    'paymentStatus': res['paymentStatus'] ?? 'paid',
  };
}

List<Map<String, dynamic>> _emailItems(Map<String, dynamic> sale) => [
      for (final item in (sale['items'] as List))
        {
          'name': item['productName'] ?? item['name'] ?? 'Item',
          'quantity': item['quantity'] ?? item['qty'] ?? 0,
          'price': item['unitPrice'] ?? item['price'] ?? 0,
        }
    ];

/// Emails the customer's receipt and the owner's notice when online and the
/// customer left an email. Returns true when an email went out. Failures are
/// logged and rethrown so the screen can say the sale stands but email failed.
Future<bool> sendFuelSaleEmails(BuildContext context, Map<String, dynamic> sale, String paymentLabel) async {
  final connectivity = context.read<ConnectivityProvider>();
  final business = context.read<BusinessProvider>().currentBusiness;
  final user = context.read<AuthProvider>().currentUser;
  if (business == null || !connectivity.isConnected) return false;
  final customerEmail = sale['customerEmail'] as String?;
  if (customerEmail == null || customerEmail.isEmpty) return false;

  final emailService = WebEmailReceiptService();
  final total = _d(sale['total']);
  await emailService.sendReceiptEmail(
    recipientEmail: customerEmail,
    receiptNumber: sale['id'].toString(),
    businessName: business.name,
    customerName: sale['customerName'] ?? 'Valued Customer',
    totalAmount: total,
    subtotal: _d(sale['subtotal']),
    tax: _d(sale['tax']),
    items: _emailItems(sale),
    paymentMethod: paymentLabel,
    businessLogo: business.logoUrl,
    businessContact: business.phone,
  );

  final ownerEmail = user?.email ?? business.email ?? '';
  if (ownerEmail.isNotEmpty) {
    final ok = await emailService.sendSalesNotification(
      ownerEmail: ownerEmail,
      businessName: business.name,
      customerName: sale['customerName'] ?? 'Walk-in Customer',
      customerEmail: customerEmail,
      totalAmount: total,
      items: _emailItems(sale),
      paymentMethod: paymentLabel,
      receiptNumber: sale['id'].toString(),
    );
    try {
      await NotificationAndEmailService().logNotificationEvent(
        businessId: business.id,
        type: 'sale',
        channel: 'email',
        recipient: ownerEmail,
        success: ok,
        orderId: sale['id'].toString(),
      );
    } catch (e) {
      debugPrint('[FuelPump] Notification log failed: $e');
    }
  }
  return true;
}

/// Sends the "order success" alert to the signed-in user on plans that have
/// email receipts. Never throws.
Future<void> sendFuelOrderAlert(BuildContext context, Map<String, dynamic> res) async {
  try {
    final canSend = context.read<BusinessProvider>().hasFeatureAccess('email_receipts');
    final email = context.read<AuthProvider>().currentUser?.email;
    if (!canSend || email == null || email.isEmpty) return;
    await EmailService().sendOrderSuccessAlert(email, {
      'order_type': 'fuel_sale',
      'itemsCount': ((res['items'] as List?) ?? const []).length.toString(),
      'total': (res['total'] ?? 0).toString(),
    });
  } catch (_) {}
}

/// Opens the post-sale receipt actions (print, share, email).
Future<void> showFuelReceipt(BuildContext context, Map<String, dynamic> sale) async {
  try {
    await ReceiptManager.handlePostSale(context, sale, invoiceGeneratedBeforeCheckout: true);
  } catch (e) {
    debugPrint('[FuelPump] Receipt handling error: $e');
  }
}
