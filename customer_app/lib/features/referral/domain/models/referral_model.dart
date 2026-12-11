class ReferralStats {
  final String code;
  final int referredCount;
  final int coinsEarned;
  final double totalSaved;

  const ReferralStats({
    required this.code,
    required this.referredCount,
    required this.coinsEarned,
    required this.totalSaved,
  });

  /// Reads GET /api/referrals/my-code: { referralCode, totalReferrals,
  /// completedReferrals, totalCoinsEarned }. Older key names are accepted too.
  factory ReferralStats.fromJson(Map<String, dynamic> json) {
    int asInt(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    return ReferralStats(
      code: (json['referralCode'] ?? json['code']) as String? ?? '',
      referredCount: asInt(json['totalReferrals'] ?? json['referredCount']),
      coinsEarned: asInt(json['totalCoinsEarned'] ?? json['coinsEarned']),
      totalSaved: (json['totalSaved'] as num?)?.toDouble() ?? 0.0,
    );
  }

  Map<String, dynamic> toJson() => {
    'code': code,
    'referredCount': referredCount,
    'coinsEarned': coinsEarned,
    'totalSaved': totalSaved,
  };

  @override
  String toString() =>
      'ReferralStats(code: $code, referredCount: $referredCount)';
}

class ReferralHistory {
  final String referredUserName;
  final String status;
  final int coinsEarned;
  final DateTime createdAt;

  /// Why an admin didn't reward this referral (status Rejected).
  final String? rejectionReason;

  const ReferralHistory({
    required this.referredUserName,
    required this.status,
    required this.coinsEarned,
    required this.createdAt,
    this.rejectionReason,
  });

  factory ReferralHistory.fromJson(Map<String, dynamic> json) {
    return ReferralHistory(
      // Friends who haven't set a name yet come back as null.
      referredUserName:
          (json['referredUserName'] as String?)?.trim().isNotEmpty == true
              ? (json['referredUserName'] as String).trim()
              : 'A friend',
      status: json['status'] as String? ?? 'pending',
      coinsEarned: json['coinsEarned'] as int? ?? 0,
      createdAt:
          json['createdAt'] != null
              ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
              : DateTime.now(),
      rejectionReason:
          (json['rejectionReason'] as String?)?.trim().isNotEmpty == true
              ? (json['rejectionReason'] as String).trim()
              : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'referredUserName': referredUserName,
    'status': status,
    'coinsEarned': coinsEarned,
    'createdAt': createdAt.toIso8601String(),
    if (rejectionReason != null) 'rejectionReason': rejectionReason,
  };

  /// The API reports "Pending" until the friend's first order is delivered,
  /// then "AwaitingCheck" while Pezvo checks the friend's number, then
  /// "Completed" (coins paid to both sides) or "Rejected" (with a reason).
  bool get isPaid {
    final s = status.toLowerCase();
    return s == 'completed' || s == 'paid';
  }

  bool get isPending => status.toLowerCase() == 'pending';
  bool get isUnderReview => status.toLowerCase() == 'awaitingcheck';
  bool get isRejected => status.toLowerCase() == 'rejected';
  bool get isExpired => status.toLowerCase() == 'expired';

  /// Chip text on the Refer & Earn list.
  String get statusLabel {
    if (isPaid) return coinsEarned > 0 ? 'Rewarded +$coinsEarned' : 'Rewarded';
    if (isUnderReview) return 'Under review';
    if (isRejected) return 'Not rewarded';
    if (isExpired) return 'Expired';
    return 'Pending';
  }

  /// Line under the friend's name. [joined] is the formatted join date.
  String detail(String joined) {
    if (isPaid) return joined.isEmpty ? 'Reward added' : 'Joined $joined';
    if (isUnderReview) return 'Order delivered \u2014 reward under review';
    if (isRejected) {
      return rejectionReason == null
          ? 'Not rewarded'
          : 'Not rewarded: $rejectionReason';
    }
    if (isExpired) return 'This invite expired';
    return 'Waiting for their first delivery';
  }

  bool get isNotOrdered => status.toLowerCase() == 'not_ordered';

  @override
  String toString() =>
      'ReferralHistory(name: $referredUserName, status: $status)';
}
