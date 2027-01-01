import 'firestore_compat.dart';

/// Auto-repair data used to live in top-level Firestore collections that were
/// filtered by a `businessId` field. They now live under the business, in the
/// `auto_<name>` document collections of the ManageCare API.
CollectionReference<Map<String, dynamic>> autoCol(
    String businessId, String name) {
  return FirebaseFirestore.instance
      .collection('businesses')
      .doc(businessId)
      .collection('auto_$name');
}
