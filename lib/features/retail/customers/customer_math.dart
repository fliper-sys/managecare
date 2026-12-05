/// Pure rules for the customer list and add screens. Same fields and checks
/// as the old screens.
library;

String customerName(Map<String, dynamic> c) => (c['fullName'] ?? c['name'] ?? 'Unknown').toString();
String customerPhone(Map<String, dynamic> c) => (c['phoneNumber'] ?? c['phone'] ?? 'N/A').toString();
String customerId(Map<String, dynamic> c) => (c['id'] ?? '').toString();

/// Search by name, phone or email, case-insensitive; blank returns everything.
List<Map<String, dynamic>> filterCustomers(List<Map<String, dynamic>> all, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  return all.where((c) {
    final name = (c['fullName'] ?? c['name'] ?? '').toString().toLowerCase();
    final phone = (c['phoneNumber'] ?? c['phone'] ?? '').toString().toLowerCase();
    final email = (c['email'] ?? '').toString().toLowerCase();
    return name.contains(q) || phone.contains(q) || email.contains(q);
  }).toList();
}

String purchasesLabel(Object? totalPurchases) => 'NGN ${totalPurchases ?? 0}';

final _emailRe = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');

Map<String, String> validateCustomer({required String name, required String email, required String phone}) => {
      if (name.trim().isEmpty) 'name': 'Please enter customer name',
      if (email.trim().isNotEmpty && !_emailRe.hasMatch(email.trim())) 'email': 'Please enter a valid email',
      if (phone.trim().isEmpty) 'phone': 'Please enter phone number',
    };

const customerTypes = ['Individual', 'Business'];

class CustomerInput {
  const CustomerInput({required this.name, this.email = '', required this.phone, this.address = '', this.city = '', this.state = '', this.notes = '', this.type = 'Individual', this.isVip = false, this.photoUrl});
  final String name, email, phone, address, city, state, notes, type;
  final bool isVip;
  final String? photoUrl;
}

/// The record sent to the backend and queued for sync.
Map<String, dynamic> customerPayload(String businessId, CustomerInput i, DateTime now) => {
      'businessId': businessId,
      'name': i.name.trim(),
      'fullName': i.name.trim(),
      'email': i.email.trim(),
      'phone': i.phone.trim(),
      'phoneNumber': i.phone.trim(),
      'address': i.address.trim(),
      'city': i.city.trim(),
      'state': i.state.trim(),
      'notes': i.notes.trim(),
      'customerType': i.type,
      'isVip': i.isVip,
      'isActive': true,
      'profilePhotoUrl': i.photoUrl,
      'createdAt': now,
      'updatedAt': now,
      'totalOrders': 0,
      'totalPurchases': 0,
    };

/// The copy kept in the local database.
Map<String, dynamic> localCustomer(String businessId, String id, CustomerInput i, DateTime now, {required bool synced}) => {
      'id': id,
      'businessId': businessId,
      'name': i.name.trim(),
      'email': i.email.trim(),
      'phone': i.phone.trim(),
      'address': i.address.trim(),
      'city': i.city.trim(),
      'state': i.state.trim(),
      'loyaltyPoints': 0,
      'totalPurchases': 0,
      'isActive': 1,
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      'syncStatus': synced ? 'synced' : 'pending',
    };
