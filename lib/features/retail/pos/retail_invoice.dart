import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../design/components/components.dart';
import '../../../design/notify.dart';
import '../../../design/status_island.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/business_provider.dart';
import '../../../services/pdf_invoice_generator.dart';
import '../../../services/web_download.dart' as web_download;
import '../../../templates/catalogue_cart/catalogue_cart.dart';
import 'invoice_builder.dart';

/// Makes an invoice PDF from the open cart, the same one the old sales screen
/// made, and offers Print and Share or Download.
///
/// Differences from the old flow:
///  - it carries the cart's tax percent and discount (the old one used 0);
///  - it uses the customer chosen in the checkout sheet;
///  - the PDF is still delivered if saving the invoice record fails, and the
///    island says the record was not saved (the old flow stopped with an error).
///
/// Checks the same subscription feature as the old flow ('basic_sales').
Future<void> createRetailInvoice(
  BuildContext context, {
  required CartState cart,
  CheckoutInput? input,
}) async {
  if (cart.isEmpty) {
    notify(context, 'Add items first', subtitle: 'An invoice needs at least one item', badge: 'CART', tone: IslandTone.warn);
    return;
  }
  final auth = context.read<AuthProvider>();
  final businessProvider = context.read<BusinessProvider>();
  final business = businessProvider.currentBusiness;
  if (business == null) {
    notify(context, 'Business not ready', subtitle: 'Try again in a moment', badge: 'WAIT', tone: IslandTone.warn);
    return;
  }

  try {
    final access = await businessProvider.canAccessFeatureEnhanced(
      'basic_sales',
      context: 'retail_invoice_generation',
      userRole: auth.currentUser?.role,
    );
    if (!(access['ok'] as bool? ?? false)) {
      if (context.mounted) {
        notify(context, 'Invoices are not available',
            subtitle: businessProvider.getSubscriptionBlockedMessage(feature: 'basic_sales'), badge: 'PLAN', tone: IslandTone.warn);
      }
      return;
    }

    final draft = InvoiceDraft.fromCart(cart);
    final customer = input?.customerRef;
    final customerName = (input?.customer?.trim().isNotEmpty ?? false) ? input!.customer!.trim() : 'Walk-in Customer';
    final phone = customer?.phone?.trim();

    final Uint8List pdf = await PdfInvoiceGenerator.generateInvoicePdfBytes(
      businessName: business.name,
      invoiceNumber: draft.number,
      invoiceDate: draft.createdAt,
      cartItems: draft.items,
      subtotal: draft.subtotal,
      tax: draft.tax,
      discount: draft.discount,
      total: draft.total,
      customerName: customerName,
      customerEmail: customer?.email,
      businessAddress: business.address,
      businessPhone: business.phone,
      businessEmail: business.email,
      cashierName: auth.currentUser?.fullName,
      businessLogoUrl: business.photoUrl ?? business.logoUrl,
      subscriptionTier: business.subscriptionTier,
      businessClass: business.businessClass,
      notes: (phone != null && phone.isNotEmpty) ? 'Customer phone: $phone' : null,
    );

    var saved = true;
    try {
      await FirebaseFirestore.instance.collection('businesses').doc(business.id).collection('invoices').add({
        'invoiceNumber': draft.number,
        'businessId': business.id,
        'businessName': business.name,
        'status': 'draft',
        'source': 'retail_pos_v2',
        'customerId': customer?.id,
        'customerName': customerName,
        'customerEmail': customer?.email,
        'customerPhone': customer?.phone,
        'items': draft.items,
        'subtotal': draft.subtotal,
        'tax': draft.tax,
        'taxPercent': draft.taxPercent,
        'discount': draft.discount,
        'total': draft.total,
        'createdAt': Timestamp.fromDate(draft.createdAt),
        'updatedAt': Timestamp.fromDate(draft.createdAt),
        'createdBy': auth.currentUser?.id,
        'createdByName': auth.currentUser?.fullName,
      });
    } catch (_) {
      saved = false;
    }

    if (!context.mounted) return;
    if (!saved) {
      notify(context, 'Invoice not saved', subtitle: 'The PDF is ready, but the record could not be stored', badge: 'SAVE', tone: IslandTone.warn);
    }
    final filename = PdfInvoiceGenerator.getInvoiceFilename(draft.number);
    final choice = await showManageDialog<String>(
      context,
      title: 'Invoice ready',
      message: '${draft.number} for $customerName.',
      actions: [
        const DialogAction('Print', 'print', primary: true),
        DialogAction(kIsWeb ? 'Download' : 'Share', 'share'),
        const DialogAction('Close', 'close'),
      ],
    );
    if (!context.mounted) return;
    if (choice == 'print') {
      try {
        await Printing.layoutPdf(onLayout: (_) => Future.value(pdf), name: filename);
      } catch (e) {
        if (context.mounted) notify(context, 'Printing failed', subtitle: '$e', badge: 'PRINT', tone: IslandTone.warn);
      }
    } else if (choice == 'share') {
      await _sharePdf(context, pdf, filename);
    }
  } catch (e) {
    if (context.mounted) notify(context, 'Invoice failed', subtitle: '$e', badge: 'FAILED', tone: IslandTone.warn);
  }
}

Future<void> _sharePdf(BuildContext context, Uint8List bytes, String filename) async {
  if (kIsWeb) {
    web_download.downloadBytes(bytes, filename, 'application/pdf');
    if (context.mounted) notify(context, 'Invoice downloaded', subtitle: filename, badge: 'SAVED');
    return;
  }
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$filename');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles([XFile(file.path)], text: 'Invoice PDF', subject: 'Invoice');
  } catch (_) {
    try {
      final docs = await getApplicationDocumentsDirectory();
      final file = File('${docs.path}/$filename');
      await file.writeAsBytes(bytes);
      if (context.mounted) notify(context, 'Invoice saved', subtitle: file.path, badge: 'SAVED');
    } catch (_) {
      if (context.mounted) notify(context, 'Could not save the invoice PDF', badge: 'FAILED', tone: IslandTone.warn);
    }
  }
}
