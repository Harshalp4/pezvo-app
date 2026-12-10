class SpinStatusModel {
  final bool canSpin;
  final DateTime? lastSpinAt;
  final DateTime? nextAvailableAt;

  const SpinStatusModel({
    required this.canSpin,
    this.lastSpinAt,
    this.nextAvailableAt,
  });

  factory SpinStatusModel.fromJson(Map<String, dynamic> json) {
    return SpinStatusModel(
      canSpin: json['canSpin'] as bool? ?? false,
      lastSpinAt:
          json['lastSpinAt'] != null
              ? DateTime.tryParse(json['lastSpinAt'] as String)
              : null,
      nextAvailableAt:
          json['nextSpinAvailableAt'] != null
              ? DateTime.tryParse(json['nextSpinAvailableAt'] as String)
              : (json['nextAvailableAt'] != null
                  ? DateTime.tryParse(json['nextAvailableAt'] as String)
                  : null),
    );
  }
}

class GameStatusModel {
  final String gameType;
  final int playsToday;
  final int maxPlaysPerDay;
  final bool canPlay;
  final int coinsEarnedToday;
  final DateTime? nextAvailableAt;

  const GameStatusModel({
    required this.gameType,
    required this.playsToday,
    required this.maxPlaysPerDay,
    required this.canPlay,
    required this.coinsEarnedToday,
    this.nextAvailableAt,
  });

  factory GameStatusModel.fromJson(Map<String, dynamic> json) {
    return GameStatusModel(
      gameType: json['gameType'] as String? ?? '',
      playsToday: json['playsToday'] as int? ?? 0,
      maxPlaysPerDay: json['maxPlaysPerDay'] as int? ?? 0,
      canPlay: json['canPlay'] as bool? ?? false,
      coinsEarnedToday: json['coinsEarnedToday'] as int? ?? 0,
      nextAvailableAt:
          json['nextAvailableAt'] != null
              ? DateTime.tryParse(json['nextAvailableAt'] as String)
              : null,
    );
  }
}

class GamePlayResultModel {
  final int coinsAwarded;
  final int newCoinBalance;
  final int playsToday;
  final int maxPlaysPerDay;
  final bool canPlayAgain;
  final String message;

  const GamePlayResultModel({
    required this.coinsAwarded,
    required this.newCoinBalance,
    required this.playsToday,
    required this.maxPlaysPerDay,
    required this.canPlayAgain,
    required this.message,
  });

  factory GamePlayResultModel.fromJson(Map<String, dynamic> json) {
    return GamePlayResultModel(
      coinsAwarded: json['coinsAwarded'] as int? ?? 0,
      newCoinBalance: json['newCoinBalance'] as int? ?? 0,
      playsToday: json['playsToday'] as int? ?? 0,
      maxPlaysPerDay: json['maxPlaysPerDay'] as int? ?? 0,
      canPlayAgain: json['canPlayAgain'] as bool? ?? false,
      message: json['message'] as String? ?? '',
    );
  }
}

class SpinResultModel {
  final String rewardType;
  final double rewardValue;
  final String? couponCode;
  final DateTime? couponExpiresAt;
  final String message;

  /// Min order of the won coupon, from the server (null = no coupon).
  final double? couponMinOrderAmount;

  const SpinResultModel({
    required this.rewardType,
    required this.rewardValue,
    this.couponCode,
    this.couponExpiresAt,
    required this.message,
    this.couponMinOrderAmount,
  });

  factory SpinResultModel.fromJson(Map<String, dynamic> json) {
    return SpinResultModel(
      rewardType: json['rewardType']?.toString() ?? '',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 0,
      couponCode: json['couponCode'] as String?,
      couponExpiresAt:
          json['couponExpiresAt'] != null
              ? DateTime.tryParse(json['couponExpiresAt'] as String)
              : null,
      message: json['message'] as String? ?? '',
      couponMinOrderAmount: (json['couponMinOrderAmount'] as num?)?.toDouble(),
    );
  }

  /// e.g. "Valid till 24 Dec • Min order ₹199", from the coupon the server
  /// actually issued. Null when no coupon was won.
  String? get validityText =>
      couponValidityText(couponCode, couponExpiresAt, couponMinOrderAmount);
}

class ScratchCardModel {
  final String id;
  final String? orderId;
  final String? orderNumber;
  final String? rewardType;
  final double? rewardValue;
  final bool isRevealed;
  final String? couponCode;
  final DateTime createdAt;
  final DateTime? revealedAt;

  const ScratchCardModel({
    required this.id,
    this.orderId,
    this.orderNumber,
    this.rewardType,
    this.rewardValue,
    required this.isRevealed,
    this.couponCode,
    required this.createdAt,
    this.revealedAt,
  });

  factory ScratchCardModel.fromJson(Map<String, dynamic> json) {
    return ScratchCardModel(
      id: json['id'] as String? ?? '',
      orderId: json['orderId']?.toString(),
      orderNumber: json['orderNumber'] as String?,
      rewardType: json['rewardType']?.toString(),
      rewardValue: (json['rewardValue'] as num?)?.toDouble(),
      isRevealed: json['isRevealed'] as bool? ?? false,
      couponCode: json['couponCode'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      revealedAt:
          json['revealedAt'] != null
              ? DateTime.tryParse(json['revealedAt'] as String)
              : null,
    );
  }
}

class ScratchRevealModel {
  final String rewardType;
  final double rewardValue;
  final String? couponCode;
  final DateTime? couponExpiresAt;
  final String message;

  /// Min order of the won coupon, from the server (null = no coupon).
  final double? couponMinOrderAmount;

  const ScratchRevealModel({
    required this.rewardType,
    required this.rewardValue,
    this.couponCode,
    this.couponExpiresAt,
    required this.message,
    this.couponMinOrderAmount,
  });

  factory ScratchRevealModel.fromJson(Map<String, dynamic> json) {
    return ScratchRevealModel(
      rewardType: json['rewardType']?.toString() ?? '',
      rewardValue: (json['rewardValue'] as num?)?.toDouble() ?? 0,
      couponCode: json['couponCode'] as String?,
      couponExpiresAt:
          json['couponExpiresAt'] != null
              ? DateTime.tryParse(json['couponExpiresAt'] as String)
              : null,
      message: json['message'] as String? ?? '',
      couponMinOrderAmount: (json['couponMinOrderAmount'] as num?)?.toDouble(),
    );
  }

  /// e.g. "Valid till 24 Dec • Min order ₹199", from the coupon the server
  /// actually issued. Null when no coupon was won.
  String? get validityText =>
      couponValidityText(couponCode, couponExpiresAt, couponMinOrderAmount);
}

class StreakModel {
  final int currentStreak;
  final int longestStreak;
  final int totalCoinsEarned;
  final bool checkedInToday;
  final int todayReward;
  final DateTime? lastCheckIn;

  const StreakModel({
    required this.currentStreak,
    required this.longestStreak,
    required this.totalCoinsEarned,
    required this.checkedInToday,
    required this.todayReward,
    this.lastCheckIn,
  });

  factory StreakModel.fromJson(Map<String, dynamic> json) {
    return StreakModel(
      currentStreak: json['currentStreak'] as int? ?? 0,
      longestStreak: json['longestStreak'] as int? ?? 0,
      totalCoinsEarned: json['totalCoinsEarned'] as int? ?? 0,
      checkedInToday: json['checkedInToday'] as bool? ?? false,
      todayReward: json['todayReward'] as int? ?? 5,
      lastCheckIn:
          json['lastCheckIn'] != null
              ? DateTime.tryParse(json['lastCheckIn'] as String)
              : null,
    );
  }
}

class CheckInResultModel {
  final int coinsEarned;
  final int currentStreak;
  final int totalCoinsEarned;
  final String message;

  const CheckInResultModel({
    required this.coinsEarned,
    required this.currentStreak,
    required this.totalCoinsEarned,
    required this.message,
  });

  factory CheckInResultModel.fromJson(Map<String, dynamic> json) {
    return CheckInResultModel(
      coinsEarned: json['coinsEarned'] as int? ?? 0,
      currentStreak: json['currentStreak'] as int? ?? 0,
      totalCoinsEarned: json['totalCoinsEarned'] as int? ?? 0,
      message: json['message'] as String? ?? '',
    );
  }
}

class CouponModel {
  final String id;
  final String code;
  final String type;
  final double value;
  final double minOrderAmount;
  final String source;
  final bool isUsed;
  final DateTime expiresAt;
  final DateTime createdAt;

  const CouponModel({
    required this.id,
    required this.code,
    required this.type,
    required this.value,
    required this.minOrderAmount,
    required this.source,
    required this.isUsed,
    required this.expiresAt,
    required this.createdAt,
  });

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    return CouponModel(
      id: json['id'] as String? ?? '',
      code: json['code'] as String? ?? '',
      type: json['type']?.toString() ?? '',
      value: (json['value'] as num?)?.toDouble() ?? 0,
      minOrderAmount: (json['minOrderAmount'] as num?)?.toDouble() ?? 0,
      source: json['source'] as String? ?? '',
      isUsed: json['isUsed'] as bool? ?? false,
      expiresAt:
          DateTime.tryParse(json['expiresAt'] as String? ?? '') ??
          DateTime.now(),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  String get displayValue {
    switch (type) {
      case '2': // FreeDelivery
      case 'FreeDelivery':
        return 'FREE Delivery';
      case '1': // FlatDiscount
      case 'FlatDiscount':
        return '\u{20B9}${value.toInt()} OFF';
      case '0': // PercentDiscount
      case 'PercentDiscount':
        return '${value.toInt()}% OFF';
      default:
        return '\u{20B9}${value.toInt()} OFF';
    }
  }
}

class RewardsHubModel {
  final SpinStatusModel spinStatus;
  final StreakModel streak;
  final int unrevealedCards;
  final int activeCoupons;

  const RewardsHubModel({
    required this.spinStatus,
    required this.streak,
    required this.unrevealedCards,
    required this.activeCoupons,
  });

  factory RewardsHubModel.fromJson(Map<String, dynamic> json) {
    return RewardsHubModel(
      spinStatus: SpinStatusModel.fromJson(
        json['spinStatus'] as Map<String, dynamic>? ?? {},
      ),
      streak: StreakModel.fromJson(
        json['streak'] as Map<String, dynamic>? ?? {},
      ),
      unrevealedCards: json['unrevealedCards'] as int? ?? 0,
      activeCoupons: json['activeCoupons'] as int? ?? 0,
    );
  }
}

/// Validity line for a won coupon, built only from server data.
String? couponValidityText(
  String? code,
  DateTime? expiresAt,
  double? minOrderAmount,
) {
  if (code == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final parts = <String>[
    if (expiresAt != null)
      () {
        final d = expiresAt.toLocal();
        return 'Valid till ${d.day} ${months[d.month - 1]}';
      }(),
    if (minOrderAmount != null && minOrderAmount > 0)
      'Min order \u{20B9}${minOrderAmount.toStringAsFixed(0)}',
  ];
  return parts.isEmpty ? null : parts.join(' \u{2022} ');
}
