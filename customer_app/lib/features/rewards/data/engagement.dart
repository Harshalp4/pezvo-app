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

class WalletModel {
  const WalletModel({required this.balance, required this.transactions});
  final double balance;
  final List<WalletTxnModel> transactions;

  factory WalletModel.fromJson(Map<String, dynamic> j) => WalletModel(
    balance: _num(j['balance']),
    transactions: [
      for (final t in (j['transactions'] as List? ?? const []))
        if (t is Map<String, dynamic>) WalletTxnModel.fromJson(t),
    ],
  );
}

class RewardsSummaryModel {
  const RewardsSummaryModel({
    required this.walletBalance,
    required this.coinBalance,
    required this.savedTotal,
    required this.deliveredOrders,
    required this.passportEarned,
    required this.passportRequired,
    required this.unrevealedScratchCards,
  });
  final double walletBalance;
  final int coinBalance;
  final double savedTotal;
  final int deliveredOrders;
  final int passportEarned;
  final int passportRequired;
  final int unrevealedScratchCards;

  factory RewardsSummaryModel.fromJson(Map<String, dynamic> j) =>
      RewardsSummaryModel(
        walletBalance: _num(j['walletBalance']),
        coinBalance: (j['coinBalance'] as num?)?.toInt() ?? 0,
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

/// Converts coins to wallet rupees. Returns the updated wallet, or throws
/// with the server's message.
Future<WalletModel> convertCoinsToWallet(WidgetRef ref, int coins) async {
  final res = await ref
      .read(dioProvider)
      .post(ApiConstants.walletConvertCoins, data: {'coins': coins});
  return WalletModel.fromJson(_data(res.data));
}

/// Refresh everything reward-related after an order or a reveal.
void refreshEngagement(WidgetRef ref) {
  ref.invalidate(walletProvider);
  ref.invalidate(rewardsSummaryProvider);
  ref.invalidate(passportProvider);
}
