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

  const ReferralHistory({
    required this.referredUserName,
    required this.status,
    required this.coinsEarned,
    required this.createdAt,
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
    );
  }

  Map<String, dynamic> toJson() => {
    'referredUserName': referredUserName,
    'status': status,
    'coinsEarned': coinsEarned,
    'createdAt': createdAt.toIso8601String(),
  };

  /// The API reports "Pending" until the friend's first order is delivered,
  /// then "Completed" (coins paid to both sides).
  bool get isPaid {
    final s = status.toLowerCase();
    return s == 'completed' || s == 'paid';
  }

  bool get isPending => status.toLowerCase() == 'pending';
  bool get isNotOrdered => status.toLowerCase() == 'not_ordered';

  @override
  String toString() =>
      'ReferralHistory(name: $referredUserName, status: $status)';
}
