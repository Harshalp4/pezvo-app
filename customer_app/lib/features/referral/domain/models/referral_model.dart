// Refer & earn: every reward is Pezvo Cash in rupees. Amounts, the minimum
// order and when the reward is released come from the API / admin settings,
// never from the app.

int _asInt(Object? v) =>
    v is num ? v.floor() : (num.tryParse('${v ?? ''}')?.floor() ?? 0);

int? _asIntOrNull(Object? v) =>
    v == null ? null : (v is num ? v.floor() : num.tryParse('$v')?.floor());

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toLocal() : null;

String? _text(Object? v) {
  final s = (v is String ? v : null)?.trim();
  return s == null || s.isEmpty ? null : s;
}

/// "delivered" (default) or "placed".
String _creditOn(Object? v) =>
    '${v ?? ''}'.trim().toLowerCase() == 'placed' ? 'placed' : 'delivered';

class ReferralStats {
  final String code;
  final int referredCount;

  /// ₹ already credited for friends, and ₹ waiting on friends' orders.
  final int totalEarnedRupees;
  final int onHoldRupees;

  /// Rules as the server sees them (null when an old server didn't send them:
  /// fall back to config).
  final int? rewardRupees;
  final int? minOrderRupees;
  final String? creditOn;
  final double totalSaved;

  const ReferralStats({
    required this.code,
    required this.referredCount,
    this.totalEarnedRupees = 0,
    this.onHoldRupees = 0,
    this.rewardRupees,
    this.minOrderRupees,
    this.creditOn,
    this.totalSaved = 0,
  });

  /// Reads GET /api/referrals/my-code. Older key names are accepted too.
  factory ReferralStats.fromJson(Map<String, dynamic> json) {
    return ReferralStats(
      code: (json['referralCode'] ?? json['code']) as String? ?? '',
      referredCount: _asInt(json['totalReferrals'] ?? json['referredCount']),
      totalEarnedRupees: _asInt(json['totalEarnedRupees']),
      onHoldRupees: _asInt(json['onHoldRupees']),
      rewardRupees: _asIntOrNull(json['rewardRupees']),
      minOrderRupees: _asIntOrNull(json['minOrderRupees']),
      creditOn: json['creditOn'] == null ? null : _creditOn(json['creditOn']),
      totalSaved: (json['totalSaved'] as num?)?.toDouble() ?? 0.0,
    );
  }

  @override
  String toString() =>
      'ReferralStats(code: $code, referredCount: $referredCount)';
}

/// Friend reward status from the API (GET /api/referrals/friends `status`,
/// /history `rewardStatus`).
abstract final class FriendStatus {
  static const joinedNoOrder = 'joined_no_order';
  static const orderedBelowMin = 'ordered_below_min';
  static const orderInProgress = 'order_in_progress';
  static const waitingCheck = 'waiting_check';
  static const credited = 'credited';
  static const rejected = 'rejected';

  static const all = {
    joinedNoOrder,
    orderedBelowMin,
    orderInProgress,
    waitingCheck,
    credited,
    rejected,
  };

  /// Maps the old enum names (Pending / AwaitingCheck / Completed /
  /// Rejected / Expired) from servers that don't send `rewardStatus`.
  static String fromLegacy(String status) {
    switch (status.toLowerCase()) {
      case 'completed':
      case 'paid':
        return credited;
      case 'awaitingcheck':
        return waitingCheck;
      case 'rejected':
      case 'expired':
        return rejected;
      default:
        return joinedNoOrder;
    }
  }
}

/// One friend who signed up with the customer's code.
class ReferralFriend {
  final String id;
  final String name;
  final DateTime? joinedAt;
  final String status;
  final String? statusText;
  final int rewardRupees;
  final int? orderAmount;
  final DateTime? creditedAt;
  final String? rejectionReason;

  const ReferralFriend({
    this.id = '',
    required this.name,
    this.joinedAt,
    required this.status,
    this.statusText,
    this.rewardRupees = 0,
    this.orderAmount,
    this.creditedAt,
    this.rejectionReason,
  });

  String get firstName => name.split(RegExp(r'\s+')).first;

  bool get isCredited => status == FriendStatus.credited;
  bool get isRejected => status == FriendStatus.rejected;
  bool get isOnHold => !isCredited && !isRejected;

  factory ReferralFriend.fromJson(Map<String, dynamic> j) {
    final legacy = j['status']?.toString() ?? '';
    final raw =
        (j['rewardStatus'] ?? j['status'])?.toString().toLowerCase() ?? '';
    return ReferralFriend(
      id: j['id']?.toString() ?? '',
      name:
          _text(j['friendName']) ?? _text(j['referredUserName']) ?? 'A friend',
      joinedAt: _date(j['joinedAt'] ?? j['createdAt']),
      status:
          FriendStatus.all.contains(raw)
              ? raw
              : FriendStatus.fromLegacy(legacy),
      statusText: _text(j['statusText']),
      rewardRupees: _asInt(j['rewardRupees']),
      orderAmount: _asIntOrNull(j['orderAmount']),
      creditedAt: _date(j['creditedAt']),
      rejectionReason:
          _text(j['rejectionReason']) ??
          (legacy.toLowerCase() == 'expired' ? 'Expired' : null),
    );
  }
}

/// GET /api/referrals/friends.
class ReferralFriendsModel {
  final String referralCode;
  final int? rewardRupees;
  final int? friendRewardRupees;
  final int? minOrderRupees;
  final String? creditOn;
  final int totalEarnedRupees;
  final int onHoldRupees;
  final List<ReferralFriend> friends;

  const ReferralFriendsModel({
    this.referralCode = '',
    this.rewardRupees,
    this.friendRewardRupees,
    this.minOrderRupees,
    this.creditOn,
    this.totalEarnedRupees = 0,
    this.onHoldRupees = 0,
    this.friends = const [],
  });

  factory ReferralFriendsModel.fromJson(Map<String, dynamic> j) =>
      ReferralFriendsModel(
        referralCode: j['referralCode'] as String? ?? '',
        rewardRupees: _asIntOrNull(j['rewardRupees']),
        friendRewardRupees: _asIntOrNull(j['friendRewardRupees']),
        minOrderRupees: _asIntOrNull(j['minOrderRupees']),
        creditOn: j['creditOn'] == null ? null : _creditOn(j['creditOn']),
        totalEarnedRupees: _asInt(j['totalEarnedRupees']),
        onHoldRupees: _asInt(j['onHoldRupees']),
        friends: [
          for (final f in (j['friends'] as List? ?? const []))
            if (f is Map<String, dynamic>) ReferralFriend.fromJson(f),
        ],
      );

  /// Built from /history when /friends isn't there (older server).
  factory ReferralFriendsModel.fromHistory(
    List<ReferralHistory> history, {
    ReferralStats? stats,
  }) {
    final friends = [for (final h in history) h.toFriend()];
    final earned = friends
        .where((f) => f.isCredited)
        .fold<int>(0, (s, f) => s + f.rewardRupees);
    final held = friends
        .where((f) => f.isOnHold)
        .fold<int>(0, (s, f) => s + f.rewardRupees);
    return ReferralFriendsModel(
      referralCode: stats?.code ?? '',
      rewardRupees: stats?.rewardRupees,
      minOrderRupees: stats?.minOrderRupees,
      creditOn: stats?.creditOn,
      totalEarnedRupees:
          (stats?.totalEarnedRupees ?? 0) > 0
              ? stats!.totalEarnedRupees
              : earned,
      onHoldRupees: (stats?.onHoldRupees ?? 0) > 0 ? stats!.onHoldRupees : held,
      friends: friends,
    );
  }
}

class ReferralHistory {
  final String referredUserName;
  final String status;

  /// Rupee model (same values as /friends); null on older servers.
  final String? rewardStatus;
  final int rewardRupees;
  final int? orderAmount;
  final DateTime? creditedAt;
  final DateTime createdAt;

  /// Why an admin didn't reward this referral (status Rejected).
  final String? rejectionReason;

  const ReferralHistory({
    required this.referredUserName,
    required this.status,
    this.rewardStatus,
    this.rewardRupees = 0,
    this.orderAmount,
    this.creditedAt,
    required this.createdAt,
    this.rejectionReason,
  });

  factory ReferralHistory.fromJson(Map<String, dynamic> json) {
    return ReferralHistory(
      // Friends who haven't set a name yet come back as null.
      referredUserName: _text(json['referredUserName']) ?? 'A friend',
      status: json['status'] as String? ?? 'pending',
      rewardStatus: _text(json['rewardStatus']),
      rewardRupees: _asInt(json['rewardRupees']),
      orderAmount: _asIntOrNull(json['orderAmount']),
      creditedAt: _date(json['creditedAt']),
      createdAt: _date(json['createdAt']) ?? DateTime.now(),
      rejectionReason: _text(json['rejectionReason']),
    );
  }

  ReferralFriend toFriend() => ReferralFriend.fromJson({
    'referredUserName': referredUserName,
    'status': status,
    'rewardStatus': rewardStatus,
    'rewardRupees': rewardRupees,
    'orderAmount': orderAmount,
    'creditedAt': creditedAt?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'rejectionReason': rejectionReason,
  });

  /// Pending until the friend's qualifying order, then "AwaitingCheck" while
  /// Pezvo checks the referral, then "Completed" (₹ added to Pezvo Cash) or
  /// "Rejected" (with a reason).
  bool get isPaid {
    final s = status.toLowerCase();
    return s == 'completed' || s == 'paid';
  }

  bool get isPending => status.toLowerCase() == 'pending';
  bool get isUnderReview => status.toLowerCase() == 'awaitingcheck';
  bool get isRejected => status.toLowerCase() == 'rejected';
  bool get isExpired => status.toLowerCase() == 'expired';

  @override
  String toString() =>
      'ReferralHistory(name: $referredUserName, status: $status)';
}

/// The line under a friend's name on My friends. Amounts come from the API
/// (per-friend reward) and the referral rules (minimum order, credit on).
String friendStatusLine(
  ReferralFriend f, {
  required int minOrderRupees,
  required String creditOn,
  String Function(DateTime)? formatDate,
}) {
  final reward = '₹${f.rewardRupees}';
  final min = '₹$minOrderRupees';
  switch (f.status) {
    case FriendStatus.joinedNoOrder:
      return creditOn == 'placed'
          ? "No order placed yet. You'll get $reward when ${f.firstName} "
              'places an order of $min or more.'
          : "No order placed yet. You'll get $reward once ${f.firstName}'s "
              'order of $min or more is delivered.';
    case FriendStatus.orderedBelowMin:
      final amount = f.orderAmount == null ? '' : ' ₹${f.orderAmount},';
      return 'Ordered$amount below $min. Their next order of $min+ unlocks '
          'your $reward.';
    case FriendStatus.orderInProgress:
      final amount =
          f.orderAmount == null ? 'Order placed' : 'Ordered ₹${f.orderAmount}';
      return "$amount. $reward comes to you when it's delivered.";
    case FriendStatus.waitingCheck:
      return "We're checking this referral.";
    case FriendStatus.credited:
      final when = f.creditedAt;
      if (when == null) return '+$reward credited';
      final date = formatDate?.call(when) ?? '${when.day}/${when.month}';
      return '+$reward credited on $date';
    case FriendStatus.rejected:
      return f.rejectionReason ?? 'Not rewarded';
    default:
      return f.statusText ?? '';
  }
}
