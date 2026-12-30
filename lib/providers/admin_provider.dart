import 'dart:async';

import 'package:flutter/material.dart';

import '../core/utils/datetime_utils.dart';
import '../data/repositories/admin_repository.dart';
import '../services/backend_session.dart';
import '../services/email_service.dart';

/// Model for admin statistics
class AdminStats {
  final int totalBusinesses;
  final int activeUsers;
  final int totalRevenue;
  final int pendingPayments;
  final int totalTransactions;
  final int pendingSubscriptionApprovals;
  final int activeSubscriptions;
  final int restrictedBusinesses;
  final int totalMarketers;
  final List<Map<String, dynamic>> recentActivities;

  AdminStats({
    this.totalBusinesses = 0,
    this.activeUsers = 0,
    this.totalRevenue = 0,
    this.pendingPayments = 0,
    this.totalTransactions = 0,
    this.pendingSubscriptionApprovals = 0,
    this.activeSubscriptions = 0,
    this.restrictedBusinesses = 0,
    this.totalMarketers = 0,
    this.recentActivities = const [],
  });

  AdminStats copyWith({
    int? totalBusinesses,
    int? activeUsers,
    int? totalRevenue,
    int? pendingPayments,
    int? totalTransactions,
    int? pendingSubscriptionApprovals,
    int? activeSubscriptions,
    int? restrictedBusinesses,
    int? totalMarketers,
    List<Map<String, dynamic>>? recentActivities,
  }) {
    return AdminStats(
      totalBusinesses: totalBusinesses ?? this.totalBusinesses,
      activeUsers: activeUsers ?? this.activeUsers,
      totalRevenue: totalRevenue ?? this.totalRevenue,
      pendingPayments: pendingPayments ?? this.pendingPayments,
      totalTransactions: totalTransactions ?? this.totalTransactions,
      pendingSubscriptionApprovals:
          pendingSubscriptionApprovals ?? this.pendingSubscriptionApprovals,
      activeSubscriptions: activeSubscriptions ?? this.activeSubscriptions,
      restrictedBusinesses: restrictedBusinesses ?? this.restrictedBusinesses,
      totalMarketers: totalMarketers ?? this.totalMarketers,
      recentActivities: recentActivities ?? this.recentActivities,
    );
  }
}

/// Admin provider for managing admin-specific features
class AdminProvider extends ChangeNotifier {
  final EmailService _emailService = EmailService();
  final AdminRepository _adminRepository = AdminRepository();

  AdminStats _stats = AdminStats();
  bool _isLoading = false;
  String? _errorMessage;
  List<Map<String, dynamic>> _allUsers = [];
  List<Map<String, dynamic>> _allBusinesses = [];
  int _usersCollectionCount = 0;
  int _workersCollectionCount = 0;

  // Throttling: Prevent redundant Firestore calls
  DateTime? _lastStatsLoadTime;
  static const Duration _minStatsRefreshInterval = Duration(minutes: 2);
  bool _isStatsLoadInProgress = false;

  // Getters
  AdminStats get stats => _stats;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<Map<String, dynamic>> get allUsers => _allUsers;
  List<Map<String, dynamic>> get allBusinesses => _allBusinesses;
  int get pendingSubscriptionApprovalsCount =>
      _stats.pendingSubscriptionApprovals;
  int get activeSubscriptionsCount => _stats.activeSubscriptions;
  int get restrictedBusinessesCount => _stats.restrictedBusinesses;
  int get marketersCount => _stats.totalMarketers;
  int get usersTableCount => _usersCollectionCount;
  int get workersTableCount => _workersCollectionCount;
  int get activeBusinessesCount =>
      _allBusinesses.where(_isBusinessAvailable).length;

  /// Get user details from the cached list of all users.
  Map<String, dynamic>? getUserById(String userId) {
    try {
      return _allUsers.firstWhere((user) => user['id'] == userId);
    } catch (e) {
      return null;
    }
  }

  bool _readBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;

    final normalized = value?.toString().trim().toLowerCase();
    return normalized == 'true' ||
        normalized == '1' ||
        normalized == 'yes' ||
        normalized == 'active';
  }

  double _readDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value == null) return 0.0;

    final normalized = value.toString().replaceAll(',', '').trim();
    return double.tryParse(normalized) ?? 0.0;
  }

  String _readString(dynamic value) {
    return value?.toString().trim() ?? '';
  }

  String _buildMergedUserKey(String docId, Map<String, dynamic> data) {
    final email = _readString(data['email']).toLowerCase();
    if (email.isNotEmpty) return 'email:$email';

    final workerId = _readString(data['workerId']);
    if (workerId.isNotEmpty) return 'worker:$workerId';

    return 'id:$docId';
  }

  List<Map<String, dynamic>> _dedupeDashboardUsers(
    Iterable<Map<String, dynamic>> rows,
  ) {
    final byEmail = <String, Map<String, dynamic>>{};
    final withoutEmail = <Map<String, dynamic>>[];
    for (final row in rows) {
      final email = _readString(row['email']).toLowerCase();
      if (email.isEmpty) {
        withoutEmail.add(Map<String, dynamic>.from(row));
        continue;
      }
      final current = byEmail[email];
      if (current == null) {
        byEmail[email] = Map<String, dynamic>.from(row);
      } else {
        // Prefer the profile row's identity/details and retain worker linkage.
        final incomingIsProfile = _readString(row['tableSource']) == 'profiles';
        final existingIsProfile =
            _readString(current['tableSource']) == 'profiles';
        final merged =
            incomingIsProfile ? {...current, ...row} : {...row, ...current};
        // API mappers include nullable columns; don't let a sparse row erase
        // useful identity or business details from the matching record.
        for (final entry in (incomingIsProfile ? current : row).entries) {
          final value = merged[entry.key];
          if (value == null || (value is String && value.trim().isEmpty)) {
            merged[entry.key] = entry.value;
          }
        }
        merged['isWorker'] =
            _readBool(current['isWorker']) || _readBool(row['isWorker']);
        merged['tableSource'] = existingIsProfile || incomingIsProfile
            ? (merged['isWorker'] ? 'profiles+workers' : 'profiles')
            : 'workers';
        merged['tableSources'] = [
          if (existingIsProfile || incomingIsProfile) 'profiles',
          if (_readBool(current['isWorker']) || _readBool(row['isWorker']))
            'workers',
        ];
        byEmail[email] = merged;
      }
    }
    return [...byEmail.values, ...withoutEmail];
  }

  List<Map<String, dynamic>> _mergeAdminAccessibleUsers(
    QuerySnapshot<Map<String, dynamic>> usersSnapshot,
    QuerySnapshot<Map<String, dynamic>> workersSnapshot,
  ) {
    final mergedUsers = <String, Map<String, dynamic>>{};

    void mergeDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      String tableName,
    ) {
      final data = <String, dynamic>{'id': doc.id, ...doc.data()};
      final fullName = _readString(data['fullName']);
      if (_readString(data['name']).isEmpty && fullName.isNotEmpty) {
        data['name'] = fullName;
      }

      if (tableName == 'workers') {
        data['workerDocumentId'] = doc.id;
        if (_readString(data['type']).isEmpty) {
          data['type'] = 'worker';
        }
        if (_readString(data['role']).isEmpty) {
          data['role'] = 'worker';
        }
      }

      final mergeKey = _buildMergedUserKey(doc.id, data);
      final existing = mergedUsers[mergeKey];

      Map<String, dynamic> merged;
      if (existing == null) {
        merged = {...data};
      } else if (tableName == 'users') {
        merged = {...existing, ...data};
      } else {
        merged = {...data, ...existing};
      }

      final tableSources = <String>{
        if (existing != null && existing['tableSources'] is List)
          ...List<String>.from(
            (existing['tableSources'] as List).map((entry) => entry.toString()),
          ),
        tableName,
      }.toList()
        ..sort();

      merged['tableSources'] = tableSources;
      merged['tableSource'] =
          tableSources.length > 1 ? 'users+workers' : tableName;
      merged['isWorker'] = _readBool(merged['isWorker']) ||
          _readString(merged['role']).toLowerCase() == 'worker' ||
          _readString(merged['type']).toLowerCase() == 'worker' ||
          tableSources.contains('workers');

      mergedUsers[mergeKey] = merged;
    }

    for (final doc in usersSnapshot.docs) {
      mergeDoc(doc, 'users');
    }

    for (final doc in workersSnapshot.docs) {
      mergeDoc(doc, 'workers');
    }

    final result = mergedUsers.values.toList();
    result.sort((a, b) {
      final left = _readString(a['name']).isNotEmpty
          ? _readString(a['name']).toLowerCase()
          : _readString(a['email']).toLowerCase();
      final right = _readString(b['name']).isNotEmpty
          ? _readString(b['name']).toLowerCase()
          : _readString(b['email']).toLowerCase();
      return left.compareTo(right);
    });
    return result;
  }

  String _buildMergedBusinessKey(Map<String, dynamic> business) {
    final id = _readString(business['id']);
    if (id.isNotEmpty) return 'id:$id';

    final ownerId = _readString(business['ownerId'] ?? business['userId']);
    final ownerEmail =
        _readString(business['ownerEmail'] ?? business['email']).toLowerCase();
    final name =
        _readString(business['name'] ?? business['businessName']).toLowerCase();
    final type = _readString(business['businessType']).toLowerCase();

    if (ownerId.isNotEmpty && name.isNotEmpty) {
      return 'owner:$ownerId|name:$name|type:$type';
    }
    if (ownerEmail.isNotEmpty && name.isNotEmpty) {
      return 'email:$ownerEmail|name:$name|type:$type';
    }
    return 'name:$name|type:$type';
  }

  List<Map<String, dynamic>> _dedupeBusinesses(
    Iterable<Map<String, dynamic>> businesses,
  ) {
    final merged = <String, Map<String, dynamic>>{};

    for (final business in businesses) {
      final normalized = Map<String, dynamic>.from(business);
      final key = _buildMergedBusinessKey(normalized);
      final existing = merged[key];
      merged[key] = existing == null
          ? normalized
          : {
              ...existing,
              ...normalized,
              'id': _readString(existing['id']).isNotEmpty
                  ? existing['id']
                  : normalized['id'],
            };
    }

    final result = merged.values.toList();
    result.sort((a, b) {
      final left = _readString(a['name'] ?? a['businessName']).toLowerCase();
      final right = _readString(b['name'] ?? b['businessName']).toLowerCase();
      return left.compareTo(right);
    });
    return result;
  }

  bool _isBusinessAvailable(Map<String, dynamic> business) {
    return !_isBusinessRestricted(business) &&
        (business['isActive'] == null || _readBool(business['isActive'])) &&
        _isSubscriptionActive(business);
  }

  bool _isBusinessRestricted(Map<String, dynamic> business) {
    final restrictionStatus =
        (business['restrictionStatus'] ?? business['status'] ?? '')
            .toString()
            .toLowerCase();
    return _readBool(business['isRestricted']) ||
        restrictionStatus == 'restricted' ||
        restrictionStatus == 'suspended' ||
        restrictionStatus == 'blocked';
  }

  bool _isSubscriptionActive(Map<String, dynamic> business) {
    if (_readBool(
      business['isSubscriptionActive'] ?? business['hasActiveSubscription'],
    )) {
      return true;
    }

    final endDateRaw = business['subscriptionEndDate'];
    if (endDateRaw == null) {
      return false;
    }

    try {
      final endDate = parseTimestamp(endDateRaw);
      return endDate.isAfter(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  bool _hasPendingSubscriptionReview(Map<String, dynamic> business) {
    final pendingStates = {
      'pending',
      'submitted',
      'awaiting_approval',
      'awaiting-review',
      'awaiting_review',
    };
    final reviewStatus = (business['subscriptionStatus'] ??
            business['subscriptionReviewStatus'] ??
            business['requestStatus'] ??
            '')
        .toString()
        .toLowerCase();
    return pendingStates.contains(reviewStatus);
  }

  void _refreshDerivedStatsFromCache() {
    final pendingFromCache =
        _allBusinesses.where(_hasPendingSubscriptionReview).length;
    _stats = _stats.copyWith(
      totalBusinesses: _allBusinesses.length,
      activeSubscriptions: _allBusinesses.where(_isBusinessAvailable).length,
      restrictedBusinesses: _allBusinesses.where(_isBusinessRestricted).length,
      pendingSubscriptionApprovals: pendingFromCache > 0
          ? pendingFromCache
          : _stats.pendingSubscriptionApprovals,
    );
  }

  /// Load persisted admin settings.
  Future<Map<String, dynamic>> getAdminSettings() async {
    try {
      {
        return await _adminRepository.getSettings();
      }

    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return const {};
    }
  }

  /// Persist admin settings to Firestore.
  Future<bool> saveAdminSettings(Map<String, dynamic> settings) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.saveSettings(settings);
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Fetch real-time admin statistics from Firestore
  Future<void> fetchAdminStats({bool force = false}) async {
    // Prevent duplicate simultaneous requests
    if (_isStatsLoadInProgress) {
      print(
          '[AdminProvider] ⏭️ Stats load already in progress, skipping duplicate request');
      return;
    }

    // Throttle: Don't reload if we loaded recently
    if (!force && _lastStatsLoadTime != null) {
      final elapsed = DateTime.now().difference(_lastStatsLoadTime!);
      if (elapsed < _minStatsRefreshInterval) {
        print(
            '[AdminProvider] ⏭️ Skipping reload - stats refreshed ${elapsed.inSeconds}s ago');
        return;
      }
    }

    try {
      _isStatsLoadInProgress = true;
      _errorMessage = null;
      // DON'T notify yet - wait until data is fetched to avoid rebuild loop

      print('[AdminProvider] 🔄 Fetching admin statistics...');

      {
        final dashboard = await _adminRepository.fetchDashboard();
        final backendStats =
            Map<String, dynamic>.from(dashboard['stats'] as Map? ?? const {});
        _allBusinesses = _dedupeBusinesses(
          List<Map<String, dynamic>>.from(dashboard['businesses'] as List),
        );
        _allUsers = _dedupeDashboardUsers(
          List<Map<String, dynamic>>.from(dashboard['users'] as List),
        );
        _usersCollectionCount = (dashboard['usersCount'] as num?)?.toInt() ??
            _allUsers.where((u) => u['tableSource'] == 'users').length;
        _workersCollectionCount =
            (dashboard['workersCount'] as num?)?.toInt() ??
                _allUsers.where((u) => u['isWorker'] == true).length;
        _stats = AdminStats(
          totalBusinesses: (backendStats['totalBusinesses'] as num?)?.toInt() ??
              _allBusinesses.length,
          activeUsers: (backendStats['activeUsers'] as num?)?.toInt() ?? 0,
          totalRevenue: (backendStats['totalRevenue'] as num?)?.toInt() ?? 0,
          pendingPayments:
              (backendStats['pendingPayments'] as num?)?.toInt() ?? 0,
          totalTransactions:
              (backendStats['totalTransactions'] as num?)?.toInt() ?? 0,
          pendingSubscriptionApprovals:
              (backendStats['pendingSubscriptionApprovals'] as num?)?.toInt() ??
                  0,
          activeSubscriptions:
              (backendStats['activeSubscriptions'] as num?)?.toInt() ??
                  _allBusinesses.where(_isBusinessAvailable).length,
          restrictedBusinesses:
              (backendStats['restrictedBusinesses'] as num?)?.toInt() ??
                  _allBusinesses.where(_isBusinessRestricted).length,
          totalMarketers:
              (backendStats['totalMarketers'] as num?)?.toInt() ?? 0,
          recentActivities: List<Map<String, dynamic>>.from(
            backendStats['recentActivities'] as List? ?? const [],
          ),
        );
        _lastStatsLoadTime = DateTime.now();
        _isLoading = false;
        _isStatsLoadInProgress = false;
        notifyListeners();
        return;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      _isStatsLoadInProgress = false;
      print('[AdminProvider] ❌ Error fetching stats: $e');
      notifyListeners();
    }
  }

  /// Send notification to specific users
  Future<bool> sendNotificationToUsers({
    required String title,
    required String body,
    required List<String> userIds,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.broadcastNotification(
          title: title,
          body: body,
          userIds: userIds,
        );
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> grantBusinessSubscription({
    required String businessId,
    required String businessName,
    required String tier,
    required int durationDays,
    String source = 'admin_manual',
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.grantBusinessSubscription(
          businessId: businessId,
          businessName: businessName,
          tier: tier,
          durationDays: durationDays,
          source: source,
        );

        final normalizedTier = tier.toLowerCase();
        final now = DateTime.now();
        final endDate = now.add(Duration(days: durationDays));
        final idx = _allBusinesses.indexWhere((b) => b['id'] == businessId);
        if (idx >= 0) {
          _allBusinesses[idx] = {
            ..._allBusinesses[idx],
            'subscriptionTier': normalizedTier,
            'subscriptionPlan': '${normalizedTier}_${durationDays}d',
            'isSubscriptionActive': true,
            'subscriptionStatus': 'approved',
            'subscriptionReviewStatus': 'approved',
            'subscriptionEndDate': endDate.toIso8601String(),
            'subscriptionStartDate': now.toIso8601String(),
          };
        }
        _refreshDerivedStatsFromCache();

        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Send email to specific users
  Future<bool> sendEmailToUsers({
    required String subject,
    required String body,
    required List<String> userEmails,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      final normalizedRecipients = userEmails
          .map((email) => email.trim())
          .where((email) =>
              email.isNotEmpty &&
              RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email))
          .toSet()
          .toList();
      if (normalizedRecipients.isEmpty) {
        _errorMessage = 'No valid recipient emails found.';
        _isLoading = false;
        notifyListeners();
        return false;
      }

      // Keep a record of the broadcast in the admin email log.
      String? emailLogId;
      try {
        emailLogId = await _adminRepository.createEmailLog(
          subject: subject,
          body: body,
          recipients: normalizedRecipients,
        );
      } catch (e) {
        debugPrint('[AdminProvider] createEmailLog failed: $e');
      }

      final failedRecipients = <String>[];
      int sentCount = 0;
      final payload = <String, dynamic>{
        'subject': subject,
        'body': body,
        'sentAt': DateTime.now().toIso8601String(),
        'senderLabel': 'Platform Admin',
      };

      const batchSize = 10;
      for (var i = 0; i < normalizedRecipients.length; i += batchSize) {
        final batch = normalizedRecipients.skip(i).take(batchSize).toList();
        final results = await Future.wait(
          batch.map((recipient) async {
            try {
              final ok = await _emailService.sendAdminBroadcastEmail(
                recipient,
                payload,
                subject: subject,
              );
              return MapEntry(recipient, ok);
            } catch (_) {
              return MapEntry(recipient, false);
            }
          }),
        );

        for (final result in results) {
          if (result.value) {
            sentCount += 1;
          } else {
            failedRecipients.add(result.key);
          }
        }
      }

      final status = sentCount == normalizedRecipients.length
          ? 'sent'
          : sentCount == 0
              ? 'failed'
              : 'partial';
      _errorMessage = failedRecipients.isEmpty
          ? null
          : 'Some emails failed to send (${failedRecipients.length}/${normalizedRecipients.length}).';

      if (emailLogId != null) {
        try {
          await _adminRepository.completeEmailLog(
            emailLogId,
            status: status,
            sentCount: sentCount,
            failedCount: failedRecipients.length,
            failedRecipients: failedRecipients,
          );
        } catch (e) {
          debugPrint('[AdminProvider] completeEmailLog failed: $e');
        }
      }

      _isLoading = false;
      notifyListeners();
      return sentCount > 0;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Grants informational "admin yearly access" subscription metadata to
  /// every worker of a business.
  ///
  /// Note: worker access is gated at the business subscription level (see
  /// SubscriptionService.isSubscriptionActive - workers always have access
  /// whenever their business subscription is active, regardless of any
  /// per-worker flag), so this has no effect on actual access. It exists
  /// purely as an audit/display action; the previous implementation also
  /// fanned this flag out across every sales/booking/order record a worker
  /// had ever touched, but that field had no read site anywhere in the app.
  Future<bool> activateYearlySubscriptionForWorkers(String businessId) async {
    try {
      _isLoading = true;
      notifyListeners();

      await _adminRepository.grantWorkersSubscription(businessId);

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint(
          '[AdminProvider] activateYearlySubscriptionForWorkers failed: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Grants informational "admin yearly access" subscription metadata to a
  /// single worker. See [activateYearlySubscriptionForWorkers] for why this
  /// has no effect on actual access.
  Future<bool> activateYearlySubscriptionForWorker(
      String userId, String businessId) async {
    try {
      _isLoading = true;
      notifyListeners();

      await _adminRepository.grantWorkerSubscription(userId);

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint(
          '[AdminProvider] activateYearlySubscriptionForWorker failed: $e');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Send notification to all users
  Future<bool> sendBroadcastNotification({
    required String title,
    required String body,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      // Get all user IDs
      final userIds = _allUsers.map((u) => u['id'] as String).toList();

      return await sendNotificationToUsers(
        title: title,
        body: body,
        userIds: userIds,
      );
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Send email to all users
  Future<bool> sendBroadcastEmail({
    required String subject,
    required String body,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      // Get all user emails
      final userEmails =
          _allUsers.map((u) => (u['email'] ?? '').toString()).toList();

      return await sendEmailToUsers(
        subject: subject,
        body: body,
        userEmails: userEmails,
      );
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Get user details
  Future<Map<String, dynamic>?> getUserDetails(String userId) async {
    try {
      return await _adminRepository.getUser(userId);
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Update user document fields
  Future<bool> updateUser(String userId, Map<String, dynamic> updates) async {
    try {
      _isLoading = true;
      notifyListeners();

      await _adminRepository.updateUser(userId, updates);

      // Update local cache if present
      final idx = _allUsers.indexWhere((u) => u['id'] == userId);
      if (idx >= 0) {
        _allUsers[idx] = {..._allUsers[idx], ...updates};
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Remove a worker from a business without deleting the underlying user.
  Future<bool> removeWorkerFromBusiness(
      String userId, String businessId) async {
    try {
      _isLoading = true;
      notifyListeners();

      await _adminRepository.removeMemberFromBusiness(
        userId: userId,
        businessId: businessId,
      );

      final userIdx = _allUsers.indexWhere((u) => u['id'] == userId);
      if (userIdx >= 0) {
        _allUsers[userIdx] = {
          ..._allUsers[userIdx],
          'businessId': null,
          'role': 'user',
        };
      }

      final businessIdx =
          _allBusinesses.indexWhere((b) => b['id'] == businessId);
      if (businessIdx >= 0) {
        final currentWorkers =
            (_allBusinesses[businessIdx]['totalWorkers'] as num?)?.toInt() ?? 0;
        _allBusinesses[businessIdx] = {
          ..._allBusinesses[businessIdx],
          'totalWorkers': currentWorkers > 0 ? currentWorkers - 1 : 0,
        };
      }

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Get business details
  Future<Map<String, dynamic>?> getBusinessDetails(String businessId) async {
    try {
      return await _adminRepository.getBusiness(businessId);
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Get daily sales summary for a business on a specific date
  /// Returns a map with totalSales, transactionCount and items aggregation
  Future<Map<String, dynamic>> getDailySalesSummary(
      String businessId, DateTime date) async {
    try {
      return await _adminRepository.getDailySalesSummary(businessId, date);
    } catch (e) {
      return {
        'error': e.toString(),
      };
    }
  }

  /// Update business document with provided fields
  Future<bool> updateBusiness(
      String businessId, Map<String, dynamic> updates) async {
    try {
      _isLoading = true;
      notifyListeners();

      await _adminRepository.updateBusiness(businessId, updates);

      // Update local cache if present
      final idx = _allBusinesses.indexWhere((b) => b['id'] == businessId);
      if (idx >= 0) {
        _allBusinesses[idx] = {..._allBusinesses[idx], ...updates};
      }

      _refreshDerivedStatsFromCache();

      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Soft-delete a business for 30 days. Only admin can restore it.
  Future<bool> deleteBusinessCompletely(String businessId) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.softDeleteBusiness(
          businessId,
          reason: 'Deleted by admin. Recoverable only by admin for 30 days.',
        );
        await fetchAdminStats(force: true);
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> restoreDeletedBusiness(String businessId) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.restoreBusiness(businessId);
        await fetchAdminStats(force: true);
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteUserWithRecovery(String userId) async {
    try {
      if ((BackendSession.instance.currentUser?.id ?? '') == userId) {
        throw Exception(
            'You cannot delete the currently signed-in admin account.');
      }

      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.softDeleteUser(
          userId,
          reason: 'Deleted by admin. Recoverable for 30 days.',
        );
        await fetchAdminStats(force: true);
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> restoreDeletedUserAccount(String userId) async {
    try {
      _isLoading = true;
      notifyListeners();

      {
        await _adminRepository.restoreUser(userId);
        await fetchAdminStats(force: true);
        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Approve one-year subscription for a user or business
  Future<bool> approveOneYearSubscription(
      {required String businessId,
      required String businessName,
      required String tier}) async {
    return grantBusinessSubscription(
      businessId: businessId,
      businessName: businessName,
      tier: tier,
      durationDays: 365,
      source: 'admin_one_year',
    );
  }

  Future<bool> declineOneYearSubscription({
    required String businessId,
    required String businessName,
    String? reason,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      final declineReason = (reason?.trim().isNotEmpty ?? false)
          ? reason!.trim()
          : 'Declined by admin review.';

      {
        await _adminRepository.declineBusinessSubscription(
          businessId: businessId,
          reason: declineReason,
        );

        final businessIndex =
            _allBusinesses.indexWhere((b) => b['id'] == businessId);
        if (businessIndex != -1) {
          _allBusinesses[businessIndex] = {
            ..._allBusinesses[businessIndex],
            'isSubscriptionActive': false,
            'subscriptionStatus': 'declined',
            'subscriptionReviewStatus': 'declined',
            'subscriptionDeclineReason': declineReason,
          };
        }
        _refreshDerivedStatsFromCache();

        _isLoading = false;
        notifyListeners();
        return true;
      }

    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> setBusinessRestriction({
    required String businessId,
    required bool restricted,
    String? reason,
  }) async {
    try {
      _isLoading = true;
      notifyListeners();

      final trimmedReason = (reason?.trim().isNotEmpty ?? false)
          ? reason!.trim()
          : restricted
              ? 'Access restricted by admin.'
              : null;

      await _adminRepository.setBusinessRestriction(
        businessId: businessId,
        restricted: restricted,
        reason: trimmedReason,
      );

      final now = DateTime.now().toIso8601String();
      final businessIndex =
          _allBusinesses.indexWhere((b) => b['id'] == businessId);
      if (businessIndex != -1) {
        _allBusinesses[businessIndex] = {
          ..._allBusinesses[businessIndex],
          'isRestricted': restricted,
          'restrictionStatus': restricted ? 'restricted' : 'active',
          'restrictionReason': restricted ? trimmedReason : null,
          'restrictedAt': restricted ? now : null,
          'restrictionLiftedAt': restricted ? null : now,
          'isActive': restricted ? false : true,
        };
      }

      for (var i = 0; i < _allUsers.length; i++) {
        if (_allUsers[i]['businessId'] == businessId) {
          _allUsers[i] = {
            ..._allUsers[i],
            'businessRestricted': restricted,
            'businessRestrictionReason': restricted ? trimmedReason : null,
          };
        }
      }

      _refreshDerivedStatsFromCache();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }
}
