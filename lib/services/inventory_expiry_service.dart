import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'managecare_api_client.dart';
import 'notification_service.dart';

class InventoryExpiryAlertSummary {
  final int total;
  final int expired;
  final int dueToday;
  final int dueSoon;
  final int healthy;

  const InventoryExpiryAlertSummary({
    required this.total,
    required this.expired,
    required this.dueToday,
    required this.dueSoon,
    required this.healthy,
  });

  bool get hasAlerts => total > 0;
}

class InventoryExpiryAlert {
  final String productId;
  final String productName;
  final String category;
  final String unit;
  final double quantity;
  final String? storeId;
  final String? batchId;
  final String? batchLabel;
  final DateTime expiryDate;
  final bool isBatchTracked;
  final String source;

  const InventoryExpiryAlert({
    required this.productId,
    required this.productName,
    required this.category,
    required this.unit,
    required this.quantity,
    required this.expiryDate,
    required this.isBatchTracked,
    required this.source,
    this.storeId,
    this.batchId,
    this.batchLabel,
  });

  DateTime get normalizedExpiryDate =>
      DateTime(expiryDate.year, expiryDate.month, expiryDate.day);

  int get daysUntilExpiry =>
      normalizedExpiryDate.difference(_today()).inDays;

  bool get isExpired => daysUntilExpiry < 0;
  bool get expiresToday => daysUntilExpiry == 0;
  bool get expiresWithin30Days => daysUntilExpiry >= 0 && daysUntilExpiry <= 30;
  bool get expiresWithin7Days => daysUntilExpiry >= 0 && daysUntilExpiry <= 7;

  String get severity {
    if (isExpired) return 'expired';
    if (expiresToday) return 'today';
    if (expiresWithin7Days) return 'critical';
    if (expiresWithin30Days) return 'warning';
    return 'healthy';
  }

  String get uniqueKey =>
      '$productId:${batchId ?? 'inventory'}:${normalizedExpiryDate.toIso8601String()}';

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }
}

class InventoryExpiryService {
  InventoryExpiryService();

  Future<List<InventoryExpiryAlert>> fetchAlerts(
    String businessId, {
    int warningDays = 30,
  }) async {
    if (businessId.trim().isEmpty) return const [];

    final response = await ManagecareApiClient.instance.get(
      '/api/inventory-alerts/$businessId/expiry',
      query: {'days': warningDays},
    );
    final payload = response is Map && response['data'] is Map
        ? Map<String, dynamic>.from(response['data'] as Map)
        : <String, dynamic>{};
    List<Map<String, dynamic>> rows(dynamic v) => v is List
        ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
        : <Map<String, dynamic>>[];
    final products = rows(payload['products']);
    final batches = rows(payload['batches']);

    final byId = {for (final p in products) p['id'].toString(): p};
    final alerts = <InventoryExpiryAlert>[];
    final seenKeys = <String>{};

    for (final data in products) {
      final expiry = _parseDate(data['expiry_date']);
      final name = (data['name'] ?? '').toString().trim();
      if (expiry == null || name.isEmpty) continue;
      final alert = InventoryExpiryAlert(
        productId: data['id'].toString(),
        productName: name,
        category: (data['category'] ?? 'Uncategorized').toString(),
        unit: (data['unit'] ?? 'pcs').toString(),
        quantity: _toDouble(data['quantity']),
        storeId: data['store_id']?.toString(),
        expiryDate: expiry,
        isBatchTracked: false,
        source: 'inventory',
      );
      if (_shouldIncludeAlert(alert, warningDays) &&
          seenKeys.add(alert.uniqueKey)) {
        alerts.add(alert);
      }
    }

    for (final batch in batches) {
      final expiry = _parseDate(batch['expiry_date']);
      if (expiry == null) continue;
      final productId = batch['inventory_id'].toString();
      final product = byId[productId];
      final name = (product?['name'] ?? batch['product_name'] ?? '').toString().trim();
      final alert = InventoryExpiryAlert(
        productId: productId,
        productName: name.isEmpty ? 'Product' : name,
        category: (product?['category'] ?? 'Uncategorized').toString(),
        unit: (batch['unit'] ?? product?['unit'] ?? 'pcs').toString(),
        quantity: _toDouble(batch['remaining_quantity']),
        storeId: product?['store_id']?.toString(),
        batchId: batch['id'].toString(),
        batchLabel: (batch['batch_label'] ?? '').toString().trim(),
        expiryDate: expiry,
        isBatchTracked: true,
        source: 'batch',
      );
      if (_shouldIncludeAlert(alert, warningDays) &&
          seenKeys.add(alert.uniqueKey)) {
        alerts.add(alert);
      }
    }

    alerts.sort((a, b) {
      final severityCompare =
          _severityRank(a.severity).compareTo(_severityRank(b.severity));
      if (severityCompare != 0) return severityCompare;
      final dateCompare = a.expiryDate.compareTo(b.expiryDate);
      if (dateCompare != 0) return dateCompare;
      return a.productName.toLowerCase().compareTo(b.productName.toLowerCase());
    });

    return alerts;
  }

  InventoryExpiryAlertSummary summarize(List<InventoryExpiryAlert> alerts) {
    var expired = 0;
    var dueToday = 0;
    var dueSoon = 0;
    var healthy = 0;

    for (final alert in alerts) {
      switch (alert.severity) {
        case 'expired':
          expired++;
          break;
        case 'today':
          dueToday++;
          break;
        case 'critical':
        case 'warning':
          dueSoon++;
          break;
        default:
          healthy++;
      }
    }

    return InventoryExpiryAlertSummary(
      total: alerts.length,
      expired: expired,
      dueToday: dueToday,
      dueSoon: dueSoon,
      healthy: healthy,
    );
  }

  Future<void> syncExpiryNotifications({
    required String businessId,
    required String ownerUserId,
    String? businessName,
    int warningDays = 30,
  }) async {
    if (businessId.trim().isEmpty || ownerUserId.trim().isEmpty) return;

    final alerts = await fetchAlerts(businessId, warningDays: warningDays);
    final summary = summarize(alerts);
    if (!summary.hasAlerts) return;

    final today = DateTime.now();
    final dayKey =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final summaryKey =
        '$dayKey:${summary.expired}:${summary.dueToday}:${summary.dueSoon}';

    // Remember the last summary sent so the same one is not repeated.
    final prefs = await SharedPreferences.getInstance();
    final prefKey = 'expiry_summary_$ownerUserId:$businessId';
    if (prefs.getString(prefKey) == summaryKey) return;

    final title = summary.expired > 0
        ? 'Expiry Alert'
        : summary.dueToday > 0
            ? 'Expiry Due Today'
            : 'Expiry Warning';
    final body = _buildSummaryBody(summary);

    try {
      await NotificationService.instance.sendNotification(title, body);
    } catch (e) {
      debugPrint('[InventoryExpiryService] Local notification failed: $e');
    }

    try {
      await ManagecareApiClient.instance.post('/api/push/send', body: {
        'title': title,
        'body': body,
        'business_id': businessId,
        'user_id': ownerUserId,
        'type': 'inventory',
        'data': {
          'kind': 'inventory_expiry_summary',
          'summaryKey': summaryKey,
          'businessName': businessName,
          'expiredCount': summary.expired,
          'dueTodayCount': summary.dueToday,
          'dueSoonCount': summary.dueSoon,
          'totalCount': summary.total,
          'warningDays': warningDays,
        },
      });
      await prefs.setString(prefKey, summaryKey);
    } catch (e) {
      debugPrint('[InventoryExpiryService] Could not save notification: $e');
    }
  }

  bool _shouldIncludeAlert(InventoryExpiryAlert alert, int warningDays) {
    return alert.isExpired ||
        alert.expiresToday ||
        (alert.daysUntilExpiry >= 0 && alert.daysUntilExpiry <= warningDays);
  }

  int _severityRank(String severity) {
    switch (severity) {
      case 'expired':
        return 0;
      case 'today':
        return 1;
      case 'critical':
        return 2;
      case 'warning':
        return 3;
      default:
        return 4;
    }
  }

  String _buildSummaryBody(InventoryExpiryAlertSummary summary) {
    final parts = <String>[];
    if (summary.expired > 0) parts.add('${summary.expired} expired');
    if (summary.dueToday > 0) parts.add('${summary.dueToday} due today');
    if (summary.dueSoon > 0) parts.add('${summary.dueSoon} due soon');
    return parts.join(' | ');
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    if (value is String && value.trim().isNotEmpty) {
      return DateTime.tryParse(value.trim());
    }
    return null;
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0.0;
  }
}
