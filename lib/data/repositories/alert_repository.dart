abstract class AlertRepository {
  /// Current alerts for a business. Stock alerts are derived live from the
  /// inventory, so there is nothing stored to dismiss or resolve.
  Future<List<Map<String, dynamic>>> getAlerts(
    String businessId, {
    String? type,
  });
}
