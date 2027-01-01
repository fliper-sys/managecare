import 'package:flutter/material.dart';

import '../core/utils/datetime_utils.dart';
import '../data/repositories/business_repository_impl.dart';
import '../models/marketer_analytics_model.dart';
import '../models/marketer_model.dart';
import '../services/managecare_api_client.dart';
import '../services/subscription_service.dart';

/// Provider for managing App Marketers
class MarketerProvider extends ChangeNotifier {
  final ManagecareApiClient _api = ManagecareApiClient.instance;

  /// A marketer's own API token. It is separate from the signed-in user's
  /// session and is sent only on the marketer's own requests.
  String? _marketerToken;

  List<MarketerModel> _marketers = [];
  MarketerModel? _currentMarketer;
  List<ReferralRecord> _referrals = [];
  final Map<String, List<MarketerClientRecord>> _clientsByMarketerEmail = {};
  final Map<String, MarketerPerformanceSnapshot> _performanceByMarketerEmail =
      {};
  List<MarketerLeaderboardEntry> _leaderboard = [];
  MarketerRewardConfig _rewardConfig = const MarketerRewardConfig();
  bool _isLoading = false;
  String? _errorMessage;

  // Getters
  List<MarketerModel> get marketers => _marketers;
  MarketerModel? get currentMarketer => _currentMarketer;
  List<ReferralRecord> get referrals => _referrals;
  List<MarketerLeaderboardEntry> get leaderboard => _leaderboard;
  MarketerRewardConfig get rewardConfig => _rewardConfig;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  Map<String, MarketerPerformanceSnapshot> get performanceByMarketerEmail =>
      _performanceByMarketerEmail;

  List<MarketerClientRecord> clientsForMarketer(String marketerEmail) {
    return List.unmodifiable(
      _clientsByMarketerEmail[_normalizeEmail(marketerEmail)] ?? const [],
    );
  }

  MarketerPerformanceSnapshot? performanceForMarketer(String marketerEmail) {
    return _performanceByMarketerEmail[_normalizeEmail(marketerEmail)];
  }

  List<MarketerClientRecord> get currentMarketerClients {
    final marketerEmail = _currentMarketer?.email;
    if (marketerEmail == null || marketerEmail.isEmpty) return const [];
    return clientsForMarketer(marketerEmail);
  }

  MarketerPerformanceSnapshot? get currentMarketerPerformance {
    final marketerEmail = _currentMarketer?.email;
    if (marketerEmail == null || marketerEmail.isEmpty) return null;
    return performanceForMarketer(marketerEmail);
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  String _normalizeEmail(String value) => value.trim().toLowerCase();

  String _readString(dynamic value) => value?.toString().trim() ?? '';

  bool _readBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;

    final normalized = _readString(value).toLowerCase();
    return normalized == 'true' ||
        normalized == '1' ||
        normalized == 'yes' ||
        normalized == 'active' ||
        normalized == 'approved';
  }

  double _readDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(_readString(value).replaceAll(',', '')) ?? 0.0;
  }

  DateTime _monthStart(DateTime value) => DateTime(value.year, value.month);

  bool _isWithinMonth(DateTime value, DateTime monthStart) {
    return value.year == monthStart.year && value.month == monthStart.month;
  }

  String _buildPeriodKey(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    return '${value.year}-$month';
  }

  String _resolveDetectedTier(Map<String, dynamic> businessData) {
    final seededTier = SubscriptionService.normalizeStoredPlanLevel(
      subscriptionTier: businessData['subscriptionTier']?.toString(),
      businessClass: businessData['businessClass']?.toString(),
    );
    final products = businessData['productCount'] is num
        ? (businessData['productCount'] as num).toInt()
        : int.tryParse(businessData['productCount']?.toString() ?? '') ?? 0;
    final staff = businessData['staffCount'] is num
        ? (businessData['staffCount'] as num).toInt()
        : int.tryParse(businessData['staffCount']?.toString() ?? '') ?? 0;
    final monthlyRevenue = businessData['monthlyRevenue'] is num
        ? (businessData['monthlyRevenue'] as num).toDouble()
        : double.tryParse(businessData['monthlyRevenue']?.toString() ?? '') ??
            0.0;

    final detectedFromMetrics = SubscriptionService.detectTier(
      products: products,
      staff: staff,
      monthlyIncome: monthlyRevenue,
      businessType: businessData['businessType']?.toString(),
    );

    return SubscriptionService.normalizeStoredPlanLevel(
      subscriptionTier: seededTier,
      businessClass: detectedFromMetrics,
    );
  }

  Map<String, dynamic> _buildIndustrySpecificSettings(
    String businessType,
    Map<String, dynamic> businessData,
  ) {
    final type = businessType
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('_', '');
    final sizeMetrics = {
      'products': businessData['productCount'] ?? 0,
      'staff': businessData['staffCount'] ?? 0,
      'monthlyIncome': businessData['monthlyRevenue'] ?? 0.0,
    };

    if (type == 'gas' ||
        type == 'petroleum' ||
        type == 'petrolstation' ||
        type == 'petroleumstation' ||
        type == 'fillingstation') {
      return {
        'fuelUnit': 'L',
        'enablePump': true,
        'receiptPrinting': true,
        'defaultFuelProductsConfigured': false,
        'stationType':
            type == 'petroleum' ? 'petroleum_station' : 'gas_station',
        'sizeMetrics': sizeMetrics,
      };
    }

    if (type == 'bakery') {
      return {
        'defaultBakeryProductsConfigured': false,
        'dailyProductionTracking': true,
        'expiryTracking': true,
        'retailPosEnabled': true,
        'sizeMetrics': sizeMetrics,
      };
    }

    return {'sizeMetrics': sizeMetrics};
  }

  bool _isFuelStationType(String businessType) {
    final type = businessType
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('_', '');
    return type == 'gas' ||
        type == 'petroleum' ||
        type == 'petrolstation' ||
        type == 'petroleumstation' ||
        type == 'fillingstation';
  }

  ReferralRecord? _pickPrimaryReferral(List<ReferralRecord> referrals) {
    if (referrals.isEmpty) return null;

    final sorted = [...referrals]..sort((a, b) {
        final statusOrder = {
          'approved': 3,
          'pending': 2,
          'rejected': 1,
        };
        final leftScore = statusOrder[a.status] ?? 0;
        final rightScore = statusOrder[b.status] ?? 0;
        if (leftScore != rightScore) {
          return rightScore.compareTo(leftScore);
        }

        return b.createdAt.compareTo(a.createdAt);
      });

    return sorted.first;
  }

  MarketerClientStatus _resolveClientStatus({
    required bool hasBusiness,
    required bool hasActiveSubscription,
    required String referralStatus,
    required DateTime? subscriptionEndDate,
  }) {
    final normalizedReferralStatus = referralStatus.toLowerCase();
    if (normalizedReferralStatus == 'rejected') {
      return MarketerClientStatus.rejected;
    }

    if (!hasBusiness) {
      return MarketerClientStatus.needsBusiness;
    }

    if (hasActiveSubscription) {
      if (subscriptionEndDate != null &&
          subscriptionEndDate.isAfter(DateTime.now()) &&
          subscriptionEndDate
                  .difference(DateTime.now())
                  .inDays
                  .clamp(-9999, 9999) <=
              _rewardConfig.expiryWarningDays) {
        return MarketerClientStatus.expiringSoon;
      }
      return MarketerClientStatus.active;
    }

    if (subscriptionEndDate != null &&
        subscriptionEndDate.isBefore(DateTime.now())) {
      return MarketerClientStatus.expired;
    }

    return MarketerClientStatus.inactive;
  }

  bool _rewardCountsTowardsMonthlyPerformance(String rewardType) {
    return rewardType == 'new_subscription_commission' ||
        rewardType == 'renewal_commission' ||
        rewardType == 'subscription_commission';
  }

  bool _rewardIsRenewal(String rewardType) {
    return rewardType == 'renewal_commission';
  }

  int _clientStatusSortValue(MarketerClientStatus status) {
    switch (status) {
      case MarketerClientStatus.expiringSoon:
        return 0;
      case MarketerClientStatus.active:
        return 1;
      case MarketerClientStatus.inactive:
        return 2;
      case MarketerClientStatus.needsBusiness:
        return 3;
      case MarketerClientStatus.expired:
        return 4;
      case MarketerClientStatus.rejected:
        return 5;
    }
  }

  Future<void> fetchMarketingOverview() async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final overview =
          await _api.get('/api/marketers/overview') as Map<String, dynamic>;
      List<Map<String, dynamic>> listOf(String key) =>
          ((overview[key] as List?) ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

      final now = DateTime.now();
      final monthStart = _monthStart(now);
      final periodKey = _buildPeriodKey(monthStart);

      _rewardConfig = MarketerRewardConfig.fromSettings(
          (overview['settings'] as Map?)?.cast<String, dynamic>());
      _marketers =
          listOf('marketers').map((json) => MarketerModel.fromJson(json)).toList();

      final usersById = <String, Map<String, dynamic>>{};
      final linkedUserIdsByMarketer = <String, Set<String>>{};
      for (final data in listOf('users')) {
        final docId = data['id'].toString();
        usersById[docId] = data;

        final marketerEmail = _normalizeEmail(
          _readString(data['referralEmail']).isNotEmpty
              ? data['referralEmail']
              : data['referredBy'],
        );
        if (marketerEmail.isNotEmpty) {
          linkedUserIdsByMarketer.putIfAbsent(marketerEmail, () => <String>{});
          linkedUserIdsByMarketer[marketerEmail]!.add(docId);
        }
      }

      final businessesById = <String, Map<String, dynamic>>{};
      final businessesByOwnerId = <String, List<Map<String, dynamic>>>{};
      for (final data in listOf('businesses')) {
        businessesById[data['id'].toString()] = data;

        final ownerId = _readString(data['ownerId']);
        if (ownerId.isEmpty) continue;
        businessesByOwnerId.putIfAbsent(
            ownerId, () => <Map<String, dynamic>>[]);
        businessesByOwnerId[ownerId]!.add(data);
      }

      for (final entry in businessesByOwnerId.entries) {
        entry.value.sort((a, b) {
          final left = parseTimestamp(
            a['updatedAt'] ??
                a['createdAt'] ??
                DateTime.fromMicrosecondsSinceEpoch(0),
          );
          final right = parseTimestamp(
            b['updatedAt'] ??
                b['createdAt'] ??
                DateTime.fromMicrosecondsSinceEpoch(0),
          );
          return right.compareTo(left);
        });
      }

      final referralsByMarketer = <String, List<ReferralRecord>>{};
      final referralsByMarketerUser = <String, List<ReferralRecord>>{};
      final allReferrals =
          listOf('referrals').map((j) => ReferralRecord.fromJson(j)).toList();
      for (final referral in allReferrals) {
        final marketerEmail = _normalizeEmail(referral.marketerEmail);
        if (marketerEmail.isEmpty) continue;

        referralsByMarketer.putIfAbsent(
            marketerEmail, () => <ReferralRecord>[]);
        referralsByMarketer[marketerEmail]!.add(referral);

        if (referral.userId.isNotEmpty) {
          final key = '$marketerEmail|${referral.userId}';
          referralsByMarketerUser.putIfAbsent(key, () => <ReferralRecord>[]);
          referralsByMarketerUser[key]!.add(referral);
          linkedUserIdsByMarketer.putIfAbsent(marketerEmail, () => <String>{});
          linkedUserIdsByMarketer[marketerEmail]!.add(referral.userId);
        }
      }

      final rewardsByMarketer = <String, List<MarketerRewardEntry>>{};
      final rewardsByMarketerUser = <String, List<MarketerRewardEntry>>{};
      final allRewards = listOf('rewards')
          .map((j) => MarketerRewardEntry.fromJson(j))
          .toList();
      for (final reward in allRewards) {
        final marketerEmail = _normalizeEmail(reward.marketerEmail);
        if (marketerEmail.isEmpty) continue;

        rewardsByMarketer.putIfAbsent(
            marketerEmail, () => <MarketerRewardEntry>[]);
        rewardsByMarketer[marketerEmail]!.add(reward);

        if (reward.userId.isNotEmpty) {
          final key = '$marketerEmail|${reward.userId}';
          rewardsByMarketerUser.putIfAbsent(key, () => <MarketerRewardEntry>[]);
          rewardsByMarketerUser[key]!.add(reward);
        }
      }

      final clientsByEmail = <String, List<MarketerClientRecord>>{};
      final performanceByEmail = <String, MarketerPerformanceSnapshot>{};

      for (final marketer in _marketers) {
        final marketerEmail = _normalizeEmail(marketer.email);
        
        // Find users with matching referralEmail
        final usersWithReferralEmail = usersById.entries
            .where((entry) => _normalizeEmail(_readString(entry.value['referralEmail'] ?? entry.value['referredBy'])) == marketerEmail)
            .map((entry) => entry.key)
            .toList();

        final businessesWithReferralEmailOwnerIds = businessesById.values
            .where((b) => _normalizeEmail(_readString(b['referralEmail'] ?? b['referredBy'])) == marketerEmail)
            .map((b) => _readString(b['ownerId']))
            .where((id) => id.isNotEmpty)
            .toList();

        final linkedUserIds = <String>{
          ...marketer.referredUserIds,
          ...?linkedUserIdsByMarketer[marketerEmail],
          ...usersWithReferralEmail,
          ...businessesWithReferralEmailOwnerIds,
        };
        
        final marketerRewards =
            rewardsByMarketer[marketerEmail] ?? const <MarketerRewardEntry>[];
        final marketerReferrals =
            referralsByMarketer[marketerEmail] ?? const <ReferralRecord>[];
        final clients = <MarketerClientRecord>[];

        for (final userId in linkedUserIds) {
          final userData = usersById[userId] ?? const <String, dynamic>{};
          final rewardKey = '$marketerEmail|$userId';
          final rewardsForUser = [
            ...(rewardsByMarketerUser[rewardKey] ??
                const <MarketerRewardEntry>[])
          ]..sort((a, b) => b.awardedAt.compareTo(a.awardedAt));
          final referralsForUser =
              referralsByMarketerUser[rewardKey] ?? const <ReferralRecord>[];
          final primaryReferral = _pickPrimaryReferral(referralsForUser);

          Map<String, dynamic>? business;
          final currentBusinessId = _readString(userData['currentBusinessId']);
          final businessIdFromUser = currentBusinessId.isNotEmpty
              ? currentBusinessId
              : _readString(userData['businessId']);

          if (businessIdFromUser.isNotEmpty) {
            business = businessesById[businessIdFromUser];
          }
          final referralBusinessId = primaryReferral?.businessId;
          if (business == null &&
              referralBusinessId != null &&
              referralBusinessId.isNotEmpty) {
            business = businessesById[referralBusinessId];
          }
          if (business == null &&
              (businessesByOwnerId[userId]?.isNotEmpty ?? false)) {
            business = businessesByOwnerId[userId]!.first;
          }

          final subscriptionStatus = _readString(
            business?['subscriptionStatus'] ?? userData['subscriptionStatus'],
          );
          final rawSubscriptionEndDate = business?['subscriptionEndDate'] ??
              userData['subscriptionEndDate'];
          final subscriptionEndDate = rawSubscriptionEndDate != null
              ? parseTimestamp(rawSubscriptionEndDate)
              : null;

          bool hasActiveSubscription = _readBool(
            business?['isSubscriptionActive'] ??
                business?['hasActiveSubscription'] ??
                userData['hasActiveSubscription'],
          );
          if (subscriptionEndDate != null) {
            hasActiveSubscription = subscriptionEndDate.isAfter(now) &&
                (hasActiveSubscription ||
                    subscriptionStatus.toLowerCase() == 'approved' ||
                    subscriptionStatus.toLowerCase() == 'active');
          }

          final monthlyRewardsForUser = rewardsForUser
              .where((reward) =>
                  _isWithinMonth(reward.awardedAt, monthStart) &&
                  _rewardCountsTowardsMonthlyPerformance(reward.rewardType))
              .toList();
          final latestReward =
              rewardsForUser.isNotEmpty ? rewardsForUser.first : null;

          final approvedReferralAmount = primaryReferral?.status == 'approved'
              ? primaryReferral!.commissionAmount
              : 0.0;
          final monthlyReferralFallback = primaryReferral != null &&
                  primaryReferral.status == 'approved' &&
                  primaryReferral.approvedAt != null &&
                  _isWithinMonth(primaryReferral.approvedAt!, monthStart)
              ? primaryReferral.commissionAmount
              : 0.0;

          final fullName = _readString(userData['fullName']).isNotEmpty
              ? _readString(userData['fullName'])
              : _readString(userData['name']).isNotEmpty
                  ? _readString(userData['name'])
                  : (primaryReferral?.userEmail?.isNotEmpty == true)
                      ? primaryReferral!.userEmail!.split('@').first
                      : 'Registered lead';
          final userEmail = _readString(userData['email']).isNotEmpty
              ? _readString(userData['email'])
              : _readString(primaryReferral?.userEmail);

          final clientStatus = _resolveClientStatus(
            hasBusiness: business != null,
            hasActiveSubscription: hasActiveSubscription,
            referralStatus: primaryReferral?.status ?? 'pending',
            subscriptionEndDate: subscriptionEndDate,
          );

          clients.add(
            MarketerClientRecord(
              userId: userId,
              marketerEmail: marketerEmail,
              userEmail: userEmail,
              fullName: fullName,
              phoneNumber: _readString(
                userData['phoneNumber'] ?? userData['phone'],
              ).isEmpty
                  ? null
                  : _readString(userData['phoneNumber'] ?? userData['phone']),
              businessId: business?['id']?.toString(),
              businessName: _readString(
                business?['name'] ?? business?['businessName'],
              ).isEmpty
                  ? null
                  : _readString(business?['name'] ?? business?['businessName']),
              businessType: _readString(
                business?['businessType'] ?? business?['type'],
              ).isEmpty
                  ? null
                  : _readString(business?['businessType'] ?? business?['type']),
              hasBusiness: business != null,
              hasActiveSubscription: hasActiveSubscription,
              subscriptionStatus: subscriptionStatus,
              subscriptionEndDate: subscriptionEndDate,
              registeredAt: userData.isNotEmpty
                  ? parseTimestamp(
                      userData['createdAt'] ??
                          userData['updatedAt'] ??
                          DateTime.now(),
                    )
                  : primaryReferral?.createdAt ?? DateTime.now(),
              lastRewardAt: latestReward?.awardedAt,
              lastApprovedAt: primaryReferral?.approvedAt,
              totalRewardEarned: rewardsForUser.isNotEmpty
                  ? rewardsForUser.fold<double>(
                      0,
                      (sum, reward) => sum + reward.amount,
                    )
                  : approvedReferralAmount,
              monthlyRewardEarned: monthlyRewardsForUser.isNotEmpty
                  ? monthlyRewardsForUser.fold<double>(
                      0,
                      (sum, reward) => sum + reward.amount,
                    )
                  : monthlyReferralFallback,
              monthlyRewardCount: monthlyRewardsForUser.isNotEmpty
                  ? monthlyRewardsForUser.length
                  : monthlyReferralFallback > 0
                      ? 1
                      : 0,
              lastCommissionAmount: latestReward?.amount ??
                  primaryReferral?.commissionAmount ??
                  0,
              referralStatus: primaryReferral?.status ?? 'pending',
              notes: primaryReferral?.notes,
              status: clientStatus,
            ),
          );
        }

        clients.sort((a, b) {
          final statusCompare = _clientStatusSortValue(a.status)
              .compareTo(_clientStatusSortValue(b.status));
          if (statusCompare != 0) return statusCompare;
          return b.registeredAt.compareTo(a.registeredAt);
        });
        clientsByEmail[marketerEmail] = clients;

        final activeClients =
            clients.where((client) => client.isCurrentlyActive).length;
        final expiringSoonClients =
            clients.where((client) => client.isExpiringSoon).length;
        final inactiveClients = clients.length - activeClients;
        final businessesAttached =
            clients.where((client) => client.hasBusiness).length;

        final monthlyRewardEntries = marketerRewards
            .where((reward) =>
                reward.periodKey == periodKey ||
                _isWithinMonth(reward.awardedAt, monthStart))
            .where((reward) =>
                _rewardCountsTowardsMonthlyPerformance(reward.rewardType))
            .toList();
        final monthlyPerformanceCount = monthlyRewardEntries.isNotEmpty
            ? monthlyRewardEntries.length
            : clients.fold<int>(
                0,
                (sum, client) => sum + client.monthlyRewardCount,
              );
        final monthlyActiveClients = monthlyRewardEntries
                    .where((reward) => reward.isFirstActivation)
                    .map((reward) => reward.userId)
                    .toSet()
                    .length >
                0
            ? monthlyRewardEntries
                .where((reward) => reward.isFirstActivation)
                .map((reward) => reward.userId)
                .toSet()
                .length
            : clients
                .where((client) =>
                    client.isCurrentlyActive &&
                    client.lastApprovedAt != null &&
                    _isWithinMonth(client.lastApprovedAt!, monthStart))
                .length;
        final monthlyRenewals = monthlyRewardEntries
            .where((reward) => _rewardIsRenewal(reward.rewardType))
            .length;
        final monthlyRewardEarned = monthlyRewardEntries.isNotEmpty
            ? monthlyRewardEntries.fold<double>(
                0,
                (sum, reward) => sum + reward.amount,
              )
            : clients.fold<double>(
                0,
                (sum, client) => sum + client.monthlyRewardEarned,
              );
        final approvedReferralTotal = marketerReferrals
            .where((referral) => referral.status == 'approved')
            .fold<double>(
              0,
              (sum, referral) => sum + referral.commissionAmount,
            );
        final rewardLedgerTotal = marketerRewards.fold<double>(
          0,
          (sum, reward) => sum + reward.amount,
        );
        final lifetimeRewardEarned = <double>[
          marketer.totalCommissionEarned,
          rewardLedgerTotal,
          approvedReferralTotal,
        ].reduce((left, right) => left > right ? left : right);

        final targetProgress = _rewardConfig.monthlyTargetSubscriptions <= 0
            ? 0.0
            : (monthlyPerformanceCount /
                    _rewardConfig.monthlyTargetSubscriptions)
                .clamp(0.0, 1.0);

        performanceByEmail[marketerEmail] = MarketerPerformanceSnapshot(
          marketerId: marketer.id,
          marketerEmail: marketerEmail,
          fullName: marketer.fullName,
          registeredClients: clients.length,
          activeClients: activeClients,
          inactiveClients: inactiveClients,
          expiringSoonClients: expiringSoonClients,
          businessesAttached: businessesAttached,
          monthlyPerformanceCount: monthlyPerformanceCount,
          monthlyActiveClients: monthlyActiveClients,
          monthlyRenewals: monthlyRenewals,
          monthlyRewardEarned: monthlyRewardEarned,
          lifetimeRewardEarned: lifetimeRewardEarned,
          monthlyTarget: _rewardConfig.monthlyTargetSubscriptions,
          targetProgress: targetProgress,
          targetReached: monthlyPerformanceCount >=
              _rewardConfig.monthlyTargetSubscriptions,
          rank: 0,
          projectedBonus: 0,
          monthStart: monthStart,
        );
      }

      final rankedSnapshots = performanceByEmail.values.toList()
        ..sort((a, b) {
          if (b.monthlyPerformanceCount != a.monthlyPerformanceCount) {
            return b.monthlyPerformanceCount
                .compareTo(a.monthlyPerformanceCount);
          }
          if (b.monthlyRewardEarned != a.monthlyRewardEarned) {
            return b.monthlyRewardEarned.compareTo(a.monthlyRewardEarned);
          }
          if (b.activeClients != a.activeClients) {
            return b.activeClients.compareTo(a.activeClients);
          }
          return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
        });

      final leaderboard = <MarketerLeaderboardEntry>[];
      for (var index = 0; index < rankedSnapshots.length; index++) {
        final snapshot = rankedSnapshots[index];
        final rank = index + 1;
        final projectedBonus = _rewardConfig.podiumBonusForRank(rank) +
            (snapshot.targetReached ? _rewardConfig.targetBonusAmount : 0);
        final updatedSnapshot = snapshot.copyWith(
          rank: rank,
          projectedBonus: projectedBonus,
        );
        performanceByEmail[snapshot.marketerEmail] = updatedSnapshot;
        leaderboard.add(
          MarketerLeaderboardEntry(
            marketerId: updatedSnapshot.marketerId,
            marketerEmail: updatedSnapshot.marketerEmail,
            fullName: updatedSnapshot.fullName,
            rank: rank,
            monthlyPerformanceCount: updatedSnapshot.monthlyPerformanceCount,
            monthlyActiveClients: updatedSnapshot.monthlyActiveClients,
            totalActiveClients: updatedSnapshot.activeClients,
            monthlyRewardEarned: updatedSnapshot.monthlyRewardEarned,
            targetProgress: updatedSnapshot.targetProgress,
            targetReached: updatedSnapshot.targetReached,
            projectedBonus: projectedBonus,
          ),
        );
      }

      _clientsByMarketerEmail
        ..clear()
        ..addAll(clientsByEmail);
      _performanceByMarketerEmail
        ..clear()
        ..addAll(performanceByEmail);
      _leaderboard = leaderboard;

      if (_currentMarketer != null) {
        final refreshedIndex = _marketers.indexWhere(
          (marketer) => marketer.id == _currentMarketer!.id,
        );
        if (refreshedIndex != -1) {
          final refreshedCurrent = _marketers[refreshedIndex];
          _currentMarketer = refreshedCurrent.copyWith(
            lastLoginAt:
                _currentMarketer!.lastLoginAt ?? refreshedCurrent.lastLoginAt,
          );
        }
      }
    } catch (e) {
      _errorMessage = 'Error loading marketer insights: $e';
      print(_errorMessage);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Fetch all marketers  String _apiError(Object e) {
    if (e is ManagecareApiException) return e.message;
    return e.toString();
  }

  Future<void> fetchMarketers() async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final data = await _api.get('/api/marketers') as List;
      _marketers = data
          .whereType<Map>()
          .map((e) => MarketerModel.fromJson(Map<String, dynamic>.from(e)))
          .toList();

      notifyListeners();
    } catch (e) {
      _errorMessage = 'Error fetching marketers: ${_apiError(e)}';
      notifyListeners();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Create a new marketer (admin)
  Future<String?> createMarketer({
    required String email,
    required String fullName,
    required String password,
    String? phoneNumber,
    String? profilePhotoUrl,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final json = await _api.post('/api/marketers', body: {
        'email': email.trim().toLowerCase(),
        'fullName': fullName.trim(),
        'password': password,
        if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
          'phoneNumber': phoneNumber.trim(),
      }) as Map<String, dynamic>;
      final created = MarketerModel.fromJson(json);
      _marketers = [created, ..._marketers];
      notifyListeners();
      return created.id;
    } catch (e) {
      _errorMessage = 'Error creating marketer: ${_apiError(e)}';
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Update a marketer (admin). Pass [clearCommissionRateOverride] to remove
  /// a custom rate.
  Future<bool> updateMarketer(
    String marketerId, {
    String? fullName,
    String? phoneNumber,
    String? profilePhotoUrl,
    bool? isActive,
    double? commissionRateOverride,
    bool clearCommissionRateOverride = false,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final json = await _api.patch('/api/marketers/$marketerId', body: {
        if (fullName != null) 'fullName': fullName.trim(),
        if (phoneNumber != null) 'phoneNumber': phoneNumber.trim(),
        if (isActive != null) 'isActive': isActive,
        if (commissionRateOverride != null)
          'commissionRateOverride': commissionRateOverride
        else if (clearCommissionRateOverride)
          'commissionRateOverride': null,
      }) as Map<String, dynamic>;
      final updated = MarketerModel.fromJson(json);
      final index = _marketers.indexWhere((m) => m.id == marketerId);
      if (index != -1) _marketers[index] = updated;
      if (_currentMarketer?.id == marketerId) _currentMarketer = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Error updating marketer: ${_apiError(e)}';
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteMarketer(String marketerId) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      await _api.delete('/api/marketers/$marketerId');
      _marketers.removeWhere((m) => m.id == marketerId);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Error deleting marketer: ${_apiError(e)}';
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Login marketer with email and password
  Future<MarketerModel?> loginMarketer(String email, String password) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final json = await _api.post('/api/marketers/login', body: {
        'email': email.trim().toLowerCase(),
        'password': password,
      }) as Map<String, dynamic>;
      _marketerToken = json['accessToken']?.toString();
      _currentMarketer =
          MarketerModel.fromJson(Map<String, dynamic>.from(json['marketer']));
      notifyListeners();
      return _currentMarketer;
    } catch (e) {
      _errorMessage = e is ManagecareApiException && e.statusCode == 401
          ? 'Invalid email or password'
          : 'Error logging in: ${_apiError(e)}';
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Logout current marketer
  void logoutMarketer() {
    _currentMarketer = null;
    _marketerToken = null;
    _referrals = [];
    notifyListeners();
  }

  /// Marketers can no longer reset their own password by typing an email and
  /// phone number: that proved nothing about who was asking. An admin resets
  /// it with [setMarketerPassword].
  Future<bool> resetMarketerPassword({
    required String email,
    required String phoneNumber,
    required String newPassword,
  }) async {
    _errorMessage =
        'Please ask a ManageCare admin to reset your password for you.';
    notifyListeners();
    return false;
  }

  /// Admin: set a marketer's password.
  Future<bool> setMarketerPassword(String marketerId, String newPassword) async {
    try {
      await _api.post('/api/marketers/$marketerId/password',
          body: {'newPassword': newPassword});
      return true;
    } catch (e) {
      _errorMessage = 'Error resetting password: ${_apiError(e)}';
      notifyListeners();
      return false;
    }
  }

  Future<bool> changeCurrentMarketerPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      if (_currentMarketer == null || _marketerToken == null) {
        throw Exception('No marketer logged in');
      }
      await _api.post('/api/marketers/me/password',
          body: {
            'currentPassword': currentPassword,
            'newPassword': newPassword,
          },
          bearer: _marketerToken);
      return true;
    } catch (e) {
      _errorMessage = 'Error changing password: ${_apiError(e)}';
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Fetch all referrals for a specific marketer
  Future<void> fetchMarketerReferrals(String marketerEmail) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final email = _normalizeEmail(marketerEmail);
      if (email.isEmpty) {
        _referrals = [];
        return;
      }

      final isOwnList = _marketerToken != null &&
          _normalizeEmail(_currentMarketer?.email ?? '') == email;
      final data = isOwnList
          ? await _api.get('/api/marketers/me/referrals',
              bearer: _marketerToken) as List
          : await _api.get('/api/marketers/referrals',
              query: {'marketerEmail': email}) as List;

      _referrals = data
          .whereType<Map>()
          .map((e) => ReferralRecord.fromJson(Map<String, dynamic>.from(e)))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (e) {
      _errorMessage = 'Error fetching referrals: ${_apiError(e)}';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Approve a referral and credit the marketer (admin)
  Future<bool> approveReferral(
    String referralId,
    String marketerEmail,
    double commissionAmount,
  ) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      await _api.post('/api/marketers/referrals/$referralId/approve',
          body: {'commissionAmount': commissionAmount});
      if (_currentMarketer != null &&
          _normalizeEmail(_currentMarketer!.email) ==
              _normalizeEmail(marketerEmail)) {
        await refreshCurrentMarketer();
      }
      return true;
    } catch (e) {
      _errorMessage = 'Error approving referral: ${_apiError(e)}';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Reject a referral (admin)
  Future<bool> rejectReferral(String referralId, String? reason) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      await _api.post('/api/marketers/referrals/$referralId/reject',
          body: {if (reason != null && reason.isNotEmpty) 'reason': reason});
      return true;
    } catch (e) {
      _errorMessage = 'Error rejecting referral: ${_apiError(e)}';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Reload the signed-in marketer's own balance and counters.
  Future<void> refreshCurrentMarketer() async {
    if (_marketerToken == null) return;
    try {
      final json = await _api.get('/api/marketers/me', bearer: _marketerToken)
          as Map<String, dynamic>;
      _currentMarketer = MarketerModel.fromJson(json);
      notifyListeners();
    } catch (_) {}
  }

  /// Add to (or remove from) a marketer's balance (admin)
  Future<bool> updateMarketerBalance(
    String marketerId,
    double amount, {
    bool addToLifetimeCommission = true,
  }) async {
    try {
      final json = await _api.post('/api/marketers/$marketerId/balance', body: {
        'amount': amount,
        'addToLifetimeCommission': addToLifetimeCommission,
      }) as Map<String, dynamic>;
      final updated = MarketerModel.fromJson(json);
      final index = _marketers.indexWhere((m) => m.id == marketerId);
      if (index != -1) _marketers[index] = updated;
      if (_currentMarketer?.id == marketerId) _currentMarketer = updated;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = 'Error updating balance: ${_apiError(e)}';
      return false;
    }
  }

  /// Credit the referring marketer's commission for an approved subscription
  /// payment (admin). The server works out the marketer, the rate and whether
  /// this is a first activation or a renewal, and ignores a repeat of the same
  /// request or transaction.
  Future<bool> creditMarketerRewardForSubscription({
    required String userId,
    required String businessId,
    required String planId,
    required double amount,
    String? marketerEmail,
    String? userEmail,
    String? businessName,
    String? requestId,
    String? transactionId,
    DateTime? approvedAt,
    String approvedBy = 'admin',
    bool refreshInsights = true,
  }) async {
    try {
      if (userId.trim().isEmpty) return false;

      final result = await _api.post('/api/marketers/rewards/credit', body: {
        'userId': userId.trim(),
        if (businessId.trim().isNotEmpty) 'businessId': businessId.trim(),
        'planId': planId,
        'amount': amount,
        if (marketerEmail != null && marketerEmail.trim().isNotEmpty)
          'marketerEmail': marketerEmail.trim(),
        if (userEmail != null && userEmail.trim().isNotEmpty)
          'userEmail': userEmail.trim(),
        if (businessName != null && businessName.trim().isNotEmpty)
          'businessName': businessName.trim(),
        if (requestId != null && requestId.trim().isNotEmpty)
          'requestId': requestId.trim(),
        if (transactionId != null && transactionId.trim().isNotEmpty)
          'transactionId': transactionId.trim(),
        if (approvedAt != null) 'approvedAt': approvedAt.toUtc().toIso8601String(),
        'approvedBy': approvedBy,
      }) as Map<String, dynamic>;

      final credited = result['credited'] == true;
      if (credited && refreshInsights) {
        await fetchMarketingOverview();
      } else {
        notifyListeners();
      }
      return credited;
    } catch (e) {
      _errorMessage = 'Error crediting marketer reward: ${_apiError(e)}';
      notifyListeners();
      return false;
    }
  }

  /// Register a new user on behalf of the marketer
  Future<String?> registerNewUser({
    required String email,
    required String password,
    required String fullName,
    String? phoneNumber,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      if (_currentMarketer == null || _marketerToken == null) {
        throw Exception('No marketer logged in');
      }

      final result = await _api.post('/api/marketers/me/register-user',
          body: {
            'email': email.trim().toLowerCase(),
            'password': password,
            'fullName': fullName.trim(),
            if (phoneNumber != null && phoneNumber.trim().isNotEmpty)
              'phoneNumber': phoneNumber.trim(),
          },
          bearer: _marketerToken) as Map<String, dynamic>;

      await refreshCurrentMarketer();
      await fetchMarketerReferrals(_currentMarketer!.email);
      return result['userId']?.toString();
    } catch (e) {
      _errorMessage = 'Error registering user: ${_apiError(e)}';
      notifyListeners();
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Register a business for a user this marketer registered
  Future<bool> registerBusinessForUser({
    required String userId,
    required Map<String, dynamic> businessData,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      if (_currentMarketer == null || _marketerToken == null) {
        throw Exception('No marketer logged in');
      }

      final businessName = businessData['businessName'] as String;
      final businessType = businessData['businessType'] as String;
      final detectedTier = _resolveDetectedTier(businessData);
      final businessPhone =
          (businessData['phone'] as String?)?.trim().isNotEmpty == true
              ? (businessData['phone'] as String).trim()
              : null;
      final industrySpecificSettings =
          _buildIndustrySpecificSettings(businessType, businessData);

      final result = await _api.post('/api/marketers/me/register-business',
          body: {
            'userId': userId,
            'businessName': businessName,
            'businessType': businessType,
            if (businessData['address'] != null)
              'address': businessData['address'].toString(),
            if (businessPhone != null) 'phone': businessPhone,
            'businessClass': detectedTier,
            'settings': {
              'industrySpecificSettings': industrySpecificSettings,
              'landmark': businessData['landmark'],
              'productCount': businessData['productCount'] ?? 0,
              'staffCount': businessData['staffCount'] ?? 0,
              'monthlyRevenue': businessData['monthlyRevenue'] ?? 0.0,
              'detectedTierSource': 'marketer_auto_detection',
            },
          },
          bearer: _marketerToken) as Map<String, dynamic>;
      final businessId = result['businessId']?.toString() ?? '';

      if (businessId.isNotEmpty) {
        final businessRepository = BusinessRepository();
        if (_isFuelStationType(businessType)) {
          await businessRepository.createDefaultFuelProducts(
            businessId,
            fuelUnit: industrySpecificSettings['fuelUnit']?.toString() ?? 'L',
          );
        } else if (businessType.toLowerCase() == 'bakery') {
          await businessRepository.createDefaultBakeryProducts(businessId);
        }
      }

      await fetchMarketerReferrals(_currentMarketer!.email);
      return true;
    } catch (e) {
      _errorMessage = 'Error registering business: ${_apiError(e)}';
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateRewardConfig({
    required int monthlyTargetSubscriptions,
    required double targetBonusAmount,
    required double rank1BonusAmount,
    required double rank2BonusAmount,
    required double rank3BonusAmount,
    required double subscriptionCommissionRate,
    required int expiryWarningDays,
  }) async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      await _api.put('/api/marketers/reward-config', body: {
        'monthlyTargetSubscriptions': monthlyTargetSubscriptions,
        'targetBonusAmount': targetBonusAmount,
        'rank1BonusAmount': rank1BonusAmount,
        'rank2BonusAmount': rank2BonusAmount,
        'rank3BonusAmount': rank3BonusAmount,
        'subscriptionCommissionRate': subscriptionCommissionRate,
        'expiryWarningDays': expiryWarningDays,
      });

      _rewardConfig = MarketerRewardConfig(
        monthlyTargetSubscriptions: monthlyTargetSubscriptions,
        targetBonusAmount: targetBonusAmount,
        rank1BonusAmount: rank1BonusAmount,
        rank2BonusAmount: rank2BonusAmount,
        rank3BonusAmount: rank3BonusAmount,
        subscriptionCommissionRate: subscriptionCommissionRate,
        expiryWarningDays: expiryWarningDays,
      );

      await fetchMarketingOverview();
      return true;
    } catch (e) {
      _errorMessage = 'Error updating marketer reward settings: ${_apiError(e)}';
      notifyListeners();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
