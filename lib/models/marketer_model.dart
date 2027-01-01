DateTime? _marketerDate(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

double _marketerNum(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0.0;

/// Model for App Marketer/Worker
class MarketerModel {
  final String id;
  final String email;
  final String fullName;
  final String? phoneNumber;
  final String password; // Hashed password
  final double balance;
  final List<String> referredUserIds; // List of user IDs they referred
  final List<Map<String, dynamic>> referrals; // Detailed referral information
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastLoginAt;
  final String? profilePhotoUrl;
  final double totalCommissionEarned;
  final int totalReferralsApproved;
  final int totalReferralsPending;
  final double? commissionRateOverride;

  MarketerModel({
    required this.id,
    required this.email,
    required this.fullName,
    this.phoneNumber,
    required this.password,
    this.balance = 0.0,
    this.referredUserIds = const [],
    this.referrals = const [],
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
    this.lastLoginAt,
    this.profilePhotoUrl,
    this.totalCommissionEarned = 0.0,
    this.totalReferralsApproved = 0,
    this.totalReferralsPending = 0,
    this.commissionRateOverride,
  });

  /// Create from the marketers API.
  factory MarketerModel.fromJson(Map<String, dynamic> data) {
    return MarketerModel(
      id: data['id']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      fullName: data['fullName']?.toString() ?? '',
      phoneNumber: data['phoneNumber']?.toString(),
      // Credentials never leave the server.
      password: '',
      balance: _marketerNum(data['balance']),
      referredUserIds: List<String>.from(
          (data['referredUserIds'] as List? ?? const []).map((e) => '$e')),
      isActive: data['isActive'] != false,
      createdAt: _marketerDate(data['createdAt']) ?? DateTime.now(),
      updatedAt: _marketerDate(data['updatedAt']) ?? DateTime.now(),
      lastLoginAt: _marketerDate(data['lastLoginAt']),
      profilePhotoUrl: data['profilePhotoUrl']?.toString(),
      totalCommissionEarned: _marketerNum(data['totalCommissionEarned']),
      totalReferralsApproved:
          (data['totalReferralsApproved'] as num?)?.toInt() ?? 0,
      totalReferralsPending:
          (data['totalReferralsPending'] as num?)?.toInt() ?? 0,
      commissionRateOverride: data['commissionRateOverride'] == null
          ? null
          : _marketerNum(data['commissionRateOverride']),
    );
  }

  /// Create a copy with modified fields
  MarketerModel copyWith({
    String? password,
    String? fullName,
    String? phoneNumber,
    double? balance,
    List<String>? referredUserIds,
    List<Map<String, dynamic>>? referrals,
    bool? isActive,
    DateTime? lastLoginAt,
    String? profilePhotoUrl,
    double? totalCommissionEarned,
    int? totalReferralsApproved,
    int? totalReferralsPending,
    double? commissionRateOverride,
  }) {
    return MarketerModel(
      id: id,
      email: email,
      fullName: fullName ?? this.fullName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      password: password ?? this.password,
      balance: balance ?? this.balance,
      referredUserIds: referredUserIds ?? this.referredUserIds,
      referrals: referrals ?? this.referrals,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
      lastLoginAt: lastLoginAt ?? this.lastLoginAt,
      profilePhotoUrl: profilePhotoUrl ?? this.profilePhotoUrl,
      totalCommissionEarned: totalCommissionEarned ?? this.totalCommissionEarned,
      totalReferralsApproved: totalReferralsApproved ?? this.totalReferralsApproved,
      totalReferralsPending: totalReferralsPending ?? this.totalReferralsPending,
      commissionRateOverride: commissionRateOverride ?? this.commissionRateOverride,
    );
  }
}

/// Model for Referral tracking
class ReferralRecord {
  final String id;
  final String marketerEmail;
  final String userId;
  final String userEmail;
  final String? businessId;
  final double commissionAmount;
  final String status; // 'pending', 'approved', 'rejected'
  final DateTime createdAt;
  final DateTime? approvedAt;
  final String? approvingAdminId;
  final String? notes;

  ReferralRecord({
    required this.id,
    required this.marketerEmail,
    required this.userId,
    required this.userEmail,
    this.businessId,
    this.commissionAmount = 0.0,
    this.status = 'pending',
    required this.createdAt,
    this.approvedAt,
    this.approvingAdminId,
    this.notes,
  });

  factory ReferralRecord.fromJson(Map<String, dynamic> data) {
    return ReferralRecord(
      id: data['id']?.toString() ?? '',
      marketerEmail: data['marketerEmail']?.toString() ?? '',
      userId: data['userId']?.toString() ?? '',
      userEmail: data['userEmail']?.toString() ?? '',
      businessId: data['businessId']?.toString(),
      commissionAmount: _marketerNum(data['commissionAmount']),
      status: data['status']?.toString() ?? 'pending',
      createdAt: _marketerDate(data['createdAt']) ?? DateTime.now(),
      approvedAt: _marketerDate(data['approvedAt']),
      approvingAdminId: data['approvingAdminId']?.toString(),
      notes: data['notes']?.toString(),
    );
  }
}
