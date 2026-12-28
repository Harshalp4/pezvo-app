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

int _int(Object? v, [int fallback = 0]) => (v as num?)?.floor() ?? fallback;

/// GET /api/rewards/games/{type}/status. Every win is Pezvo Cash (₹).
class GameStatusModel {
  final String gameType;
  final int playsToday;
  final int maxPlaysPerDay;
  final bool canPlay;
  final bool gamesEnabled;
  final int rupeesEarnedToday;

  /// What games can still win today (null when the server didn't say).
  final int? rupeesLeftToday;
  final int? maxRupeesPerPlay;
  final int? maxRupeesPerDay;
  final DateTime? nextAvailableAt;

  const GameStatusModel({
    required this.gameType,
    required this.playsToday,
    required this.maxPlaysPerDay,
    required this.canPlay,
    this.gamesEnabled = true,
    this.rupeesEarnedToday = 0,
    this.rupeesLeftToday,
    this.maxRupeesPerPlay,
    this.maxRupeesPerDay,
    this.nextAvailableAt,
  });

  factory GameStatusModel.fromJson(Map<String, dynamic> json) {
    return GameStatusModel(
      gameType: json['gameType'] as String? ?? '',
      playsToday: _int(json['playsToday']),
      maxPlaysPerDay: _int(json['maxPlaysPerDay']),
      canPlay: json['canPlay'] as bool? ?? false,
      gamesEnabled: json['gamesEnabled'] as bool? ?? true,
      rupeesEarnedToday: _int(json['rupeesEarnedToday']),
      rupeesLeftToday: (json['rupeesLeftToday'] as num?)?.floor(),
      maxRupeesPerPlay: (json['maxRupeesPerPlay'] as num?)?.floor(),
      maxRupeesPerDay: (json['maxRupeesPerDay'] as num?)?.floor(),
      nextAvailableAt:
          json['nextAvailableAt'] != null
              ? DateTime.tryParse(json['nextAvailableAt'] as String)
              : null,
    );
  }
}

/// POST /api/rewards/games/{type}/play.
class GamePlayResultModel {
  /// ₹ added to Pezvo Cash by this play.
  final int rupeesAwarded;
  final double? newWalletBalance;
  final int? rupeesLeftToday;
  final int playsToday;
  final int maxPlaysPerDay;
  final bool canPlayAgain;
  final String message;

  const GamePlayResultModel({
    required this.rupeesAwarded,
    this.newWalletBalance,
    this.rupeesLeftToday,
    required this.playsToday,
    required this.maxPlaysPerDay,
    required this.canPlayAgain,
    required this.message,
  });

  factory GamePlayResultModel.fromJson(Map<String, dynamic> json) {
    return GamePlayResultModel(
      rupeesAwarded: _int(json['rupeesAwarded']),
      newWalletBalance: (json['newWalletBalance'] as num?)?.toDouble(),
      rupeesLeftToday: (json['rupeesLeftToday'] as num?)?.floor(),
      playsToday: _int(json['playsToday']),
      maxPlaysPerDay: _int(json['maxPlaysPerDay']),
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

/// Daily check-in streak (GET /api/rewards/streak). Rewards are ₹.
class StreakModel {
  final int currentStreak;
  final int longestStreak;

  /// ₹ earned from check-ins in total.
  final int totalRupeesEarned;
  final bool checkedInToday;

  /// ₹ today's check-in gives.
  final int todayReward;

  /// ₹ for day 1..N (empty when the server didn't send it: use config).
  final List<int> rewardsRupees;
  final DateTime? lastCheckIn;

  const StreakModel({
    required this.currentStreak,
    required this.longestStreak,
    this.totalRupeesEarned = 0,
    required this.checkedInToday,
    required this.todayReward,
    this.rewardsRupees = const [],
    this.lastCheckIn,
  });

  factory StreakModel.fromJson(Map<String, dynamic> json) {
    return StreakModel(
      currentStreak: _int(json['currentStreak']),
      longestStreak: _int(json['longestStreak']),
      totalRupeesEarned: _int(json['totalRupeesEarned']),
      checkedInToday: json['checkedInToday'] as bool? ?? false,
      todayReward: _int(json['todayRewardRupees'] ?? json['todayReward'], 1),
      rewardsRupees: [
        for (final v in (json['rewardsRupees'] as List? ?? const []))
          if (v is num) v.floor(),
      ],
      lastCheckIn:
          json['lastCheckIn'] != null
              ? DateTime.tryParse(json['lastCheckIn'] as String)
              : null,
    );
  }
}

class CheckInResultModel {
  /// ₹ added to Pezvo Cash by today's check-in.
  final int rupeesEarned;
  final int currentStreak;
  final int totalRupeesEarned;
  final String message;

  const CheckInResultModel({
    required this.rupeesEarned,
    required this.currentStreak,
    required this.totalRupeesEarned,
    required this.message,
  });

  factory CheckInResultModel.fromJson(Map<String, dynamic> json) {
    return CheckInResultModel(
      rupeesEarned: _int(json['rupeesEarned']),
      currentStreak: _int(json['newStreak'] ?? json['currentStreak']),
      totalRupeesEarned: _int(json['totalRupeesEarned']),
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
