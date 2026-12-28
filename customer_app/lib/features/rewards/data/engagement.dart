import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';

// Wallet, rewards summary and wardrobe passport. Shapes match
// GET /api/wallet, /api/rewards/summary and /api/rewards/passport.

Map<String, dynamic> _data(dynamic body) {
  if (body is Map<String, dynamic>) {
    final d = body['data'];
    if (d is Map<String, dynamic>) return d;
    return body;
  }
  return const {};
}

double _num(dynamic v) => (v as num?)?.toDouble() ?? 0;

class WalletTxnModel {
  const WalletTxnModel({
    required this.id,
    required this.amount,
    required this.type,
    required this.description,
    this.orderNumber,
    required this.createdAt,
  });
  final String id;
  final double amount;
  final String type;
  final String description;
  final String? orderNumber;
  final DateTime createdAt;

  bool get isCredit => amount >= 0;

  factory WalletTxnModel.fromJson(Map<String, dynamic> j) => WalletTxnModel(
    id: j['id']?.toString() ?? '',
    amount: _num(j['amount']),
    type: j['type']?.toString() ?? '',
    description: j['description'] as String? ?? '',
    orderNumber: j['orderNumber'] as String?,
    createdAt:
        DateTime.tryParse(j['createdAt'] as String? ?? '')?.toLocal() ??
        DateTime.now(),
  );
}

/// Pezvo Cash (GET /api/wallet). Every reward lands here in rupees.
class WalletModel {
  const WalletModel({
    required this.balance,
    required this.transactions,
    this.welcomeRemaining = 0,
    this.welcomeExpiresAt,
    this.maxPercentPerOrder,
    this.maxRupeesPerOrder,
  });
  final double balance;
  final List<WalletTxnModel> transactions;

  /// Welcome money still unused, and when it expires (null = never/none).
  final double welcomeRemaining;
  final DateTime? welcomeExpiresAt;

  /// Per-order limits as the server sees them (null when not sent).
  final double? maxPercentPerOrder;
  final double? maxRupeesPerOrder;

  factory WalletModel.fromJson(Map<String, dynamic> j) => WalletModel(
    balance: _num(j['balance']),
    transactions: [
      for (final t in (j['transactions'] as List? ?? const []))
        if (t is Map<String, dynamic>) WalletTxnModel.fromJson(t),
    ],
    welcomeRemaining: _num(j['welcomeRemaining']),
    welcomeExpiresAt:
        j['welcomeExpiresAt'] is String
            ? DateTime.tryParse(j['welcomeExpiresAt'] as String)?.toLocal()
            : null,
    maxPercentPerOrder: (j['maxPercentPerOrder'] as num?)?.toDouble(),
    maxRupeesPerOrder: (j['maxRupeesPerOrder'] as num?)?.toDouble(),
  );
}

class RewardsSummaryModel {
  const RewardsSummaryModel({
    required this.walletBalance,
    required this.savedTotal,
    required this.deliveredOrders,
    required this.passportEarned,
    required this.passportRequired,
    required this.unrevealedScratchCards,
  });
  final double walletBalance;
  final double savedTotal;
  final int deliveredOrders;
  final int passportEarned;
  final int passportRequired;
  final int unrevealedScratchCards;

  factory RewardsSummaryModel.fromJson(Map<String, dynamic> j) =>
      RewardsSummaryModel(
        walletBalance: _num(j['walletBalance']),
        savedTotal: _num(j['savedTotal']),
        deliveredOrders: (j['deliveredOrders'] as num?)?.toInt() ?? 0,
        passportEarned: (j['passportEarned'] as num?)?.toInt() ?? 0,
        passportRequired: (j['passportRequired'] as num?)?.toInt() ?? 5,
        unrevealedScratchCards:
            (j['unrevealedScratchCards'] as num?)?.toInt() ?? 0,
      );
}

class PassportStamp {
  const PassportStamp({
    required this.serviceId,
    required this.serviceName,
    required this.earned,
  });
  final String serviceId;
  final String serviceName;
  final bool earned;
}

class PassportModel {
  const PassportModel({
    required this.required,
    required this.earnedCount,
    required this.stamps,
    required this.rewardIssued,
    this.rewardCouponCode,
  });
  final int required;
  final int earnedCount;
  final List<PassportStamp> stamps;
  final bool rewardIssued;
  final String? rewardCouponCode;

  int get remaining => (required - earnedCount).clamp(0, required);

  factory PassportModel.fromJson(Map<String, dynamic> j) => PassportModel(
    required: (j['required'] as num?)?.toInt() ?? 5,
    earnedCount: (j['earnedCount'] as num?)?.toInt() ?? 0,
    stamps: [
      for (final s in (j['stamps'] as List? ?? const []))
        if (s is Map<String, dynamic>)
          PassportStamp(
            serviceId: s['serviceId']?.toString() ?? '',
            serviceName: s['serviceName'] as String? ?? '',
            earned: s['earned'] as bool? ?? false,
          ),
    ],
    rewardIssued: j['rewardIssued'] as bool? ?? false,
    rewardCouponCode: j['rewardCouponCode'] as String?,
  );
}

/// Wallet balance + history. Null while signed out or on error.
final walletProvider = FutureProvider<WalletModel?>((ref) async {
  try {
    final res = await ref.watch(dioProvider).get(ApiConstants.wallet);
    return WalletModel.fromJson(_data(res.data));
  } catch (_) {
    return null;
  }
});

/// One call for everything the home screen shows about rewards.
final rewardsSummaryProvider = FutureProvider<RewardsSummaryModel?>((
  ref,
) async {
  try {
    final res = await ref.watch(dioProvider).get(ApiConstants.rewardsSummary);
    return RewardsSummaryModel.fromJson(_data(res.data));
  } catch (_) {
    return null;
  }
});

final passportProvider = FutureProvider<PassportModel?>((ref) async {
  try {
    final res = await ref.watch(dioProvider).get(ApiConstants.passport);
    return PassportModel.fromJson(_data(res.data));
  } catch (_) {
    return null;
  }
});

/// Loyalty stamp card (GET /api/rewards/loyalty-card): every Nth order free.
class LoyaltyStamp {
  const LoyaltyStamp({
    required this.orderNumber,
    required this.itemsTotal,
    required this.deliveredAt,
    required this.dropsOffAt,
  });
  final String orderNumber;
  final double itemsTotal;
  final DateTime deliveredAt;
  final DateTime dropsOffAt;
}

class LoyaltyCardModel {
  const LoyaltyCardModel({
    required this.enabled,
    required this.ordersNeeded,
    required this.minOrderAmount,
    required this.windowDays,
    required this.rewardCap,
    required this.rewardValidDays,
    required this.count,
    required this.stamps,
    this.rewardCode,
    this.rewardValue,
    this.rewardExpiresAt,
  });
  final bool enabled;
  final int ordersNeeded;
  final double minOrderAmount;
  final int windowDays;
  final double rewardCap;
  final int rewardValidDays;
  final int count;
  final List<LoyaltyStamp> stamps;
  final String? rewardCode;
  final double? rewardValue;
  final DateTime? rewardExpiresAt;

  bool get hasReward => rewardCode != null;

  /// When the oldest stamp drops off the card (null = no stamps).
  DateTime? get nextDropOff => stamps.isEmpty ? null : stamps.first.dropsOffAt;

  factory LoyaltyCardModel.fromJson(Map<String, dynamic> j) {
    DateTime? d(dynamic v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return LoyaltyCardModel(
      enabled: j['enabled'] as bool? ?? false,
      ordersNeeded: (j['ordersNeeded'] as num?)?.toInt() ?? 5,
      minOrderAmount: _num(j['minOrderAmount']),
      windowDays: (j['windowDays'] as num?)?.toInt() ?? 60,
      rewardCap: _num(j['rewardCap']),
      rewardValidDays: (j['rewardValidDays'] as num?)?.toInt() ?? 30,
      count: (j['count'] as num?)?.toInt() ?? 0,
      stamps: [
        for (final s in (j['stamps'] as List? ?? const []))
          if (s is Map<String, dynamic>)
            LoyaltyStamp(
              orderNumber: s['orderNumber'] as String? ?? '',
              itemsTotal: _num(s['itemsTotal']),
              deliveredAt: d(s['deliveredAt']) ?? DateTime.now(),
              dropsOffAt: d(s['dropsOffAt']) ?? DateTime.now(),
            ),
      ],
      rewardCode: j['rewardCode'] as String?,
      rewardValue: (j['rewardValue'] as num?)?.toDouble(),
      rewardExpiresAt: d(j['rewardExpiresAt']),
    );
  }
}

final loyaltyCardProvider = FutureProvider<LoyaltyCardModel?>((ref) async {
  try {
    final res = await ref.watch(dioProvider).get(ApiConstants.loyaltyCard);
    return LoyaltyCardModel.fromJson(_data(res.data));
  } catch (_) {
    return null;
  }
});

/// Refresh everything reward-related after an order or a reveal.
void refreshEngagement(WidgetRef ref) {
  ref.invalidate(walletProvider);
  ref.invalidate(rewardsSummaryProvider);
  ref.invalidate(passportProvider);
  ref.invalidate(loyaltyCardProvider);
}
