import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/business_provider.dart';
import '../../services/business_restriction_service.dart';

/// Opens the customer care WhatsApp chat for the current business, the same
/// way the old owner dashboard's Support tile did.
Future<void> openSupportWhatsApp(BuildContext context) async {
  final business = context.read<BusinessProvider>().currentBusiness;
  final userId = context.read<AuthProvider>().currentUser?.id;
  final messenger = ScaffoldMessenger.of(context);
  final service = BusinessRestrictionService();
  final state = await service.getRestrictionState(userId: userId, businessId: business?.id);
  final care = (state?.customerCareWhatsapp ?? '').trim();
  final number = care.isNotEmpty ? care : AppConfig.ownerWhatsappNumber;
  if (number.trim().isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('Customer support contact is not available right now.')));
    return;
  }
  final url = service.buildWhatsAppUrl(number, message: 'Hello, I need support for ${business?.name ?? 'my business'} on Manage Care.');
  final uri = Uri.tryParse(url);
  if (uri != null && await canLaunchUrl(uri)) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
    return;
  }
  messenger.showSnackBar(const SnackBar(content: Text('Could not open WhatsApp right now.')));
}
