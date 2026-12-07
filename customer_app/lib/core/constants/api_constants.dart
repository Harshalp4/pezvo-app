import '../config/api_env.dart';

class ApiConstants {
  ApiConstants._();

  /// Live API in release builds, local API in `flutter run` (see ApiEnv).
  static String get baseUrl => ApiEnv.baseUrl;

  // Auth
  static const String sendOtp = '/api/auth/send-otp';
  static const String login = '/api/auth/login';
  static const String refresh = '/api/auth/refresh';
  static const String emailSendOtp = '/api/auth/email/send-otp';
  static const String emailVerifyOtp = '/api/auth/email/verify';
  static const String googleLogin = '/api/auth/google';
  static const String appleLogin = '/api/auth/apple';

  // Google Sign-In. The *web* client ID is the OAuth audience the server
  // validates against (used as serverClientId on all platforms). Not a secret.
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
  );

  // iOS OAuth client ID (from GoogleService-Info.plist CLIENT_ID) — required for
  // Google Sign-In on iPhone/iPad. Its REVERSED_CLIENT_ID is also registered as
  // a URL scheme in ios/Runner/Info.plist. Android resolves its client from the
  // google-services config, so this is only used on iOS.
  static const String googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
  );

  // Users
  static const String me = '/api/users/me';
  static const String fcmToken = '/api/users/me/fcm-token';
  static const String savings = '/api/users/savings';
  static const String studentVerify = '/api/users/student-verify';

  // Addresses
  static const String addresses = '/api/addresses';

  // Services
  static const String services = '/api/services';

  // Slots
  static const String slots = '/api/slots';

  // Orders
  static const String orders = '/api/orders';

  // Coins
  static const String coinsBalance = '/api/coins/balance';
  static const String coinsHistory = '/api/coins/history';

  // Referrals
  static const String referralCode = '/api/referrals/my-code';
  static const String referralApply = '/api/referrals/apply';
  static const String referralHistory = '/api/referrals/history';

  // Config
  static const String config = '/api/config';

  // Home
  static const String dailyMessage = '/api/home/daily-message';
  static const String aiTip = '/api/home/ai-tip';

  // Welcome / celebration popup
  static const String welcomePopup = '/api/welcome-popup';
  static const String welcomePopupAck = '/api/welcome-popup/ack';

  // AI assistant (Book with AI + vision)
  static const String aiEnabled = '/api/ai/enabled';
  static const String aiParseBooking = '/api/ai/parse-booking';
  static const String aiParseImage = '/api/ai/parse-image';

  // In-app callback request (app-open ping + Bubbles "call me back")
  static const String appCallback = '/api/leads/app';

  // Notifications
  static const String notifications = '/api/notifications';

  // Stores
  static const String stores = '/api/stores';
  static const String nearestStore = '/api/stores/nearest';

  // Service Zones
  static const String serviceZoneCheck = '/api/service-zones/check';
  static const String activeServiceZones = '/api/service-zones/active';

  // Error Logs
  static const String errorLogs = '/api/error-logs';

  // Product analytics (customer actions, batched)
  static const String analyticsEvents = '/api/events';

  // Rewards / Gamification
  static const String rewardsHub = '/api/rewards/hub';
  static const String spinStatus = '/api/rewards/spin/status';
  static const String spin = '/api/rewards/spin';
  static const String scratchCards = '/api/rewards/scratch-cards';
  static const String streak = '/api/rewards/streak';
  static const String streakCheckIn = '/api/rewards/streak/check-in';
  static const String coupons = '/api/rewards/coupons';
  static const String wallet = '/api/wallet';
  static const String walletConvertCoins = '/api/wallet/convert-coins';
  static const String rewardsSummary = '/api/rewards/summary';
  static const String passport = '/api/rewards/passport';
  static const String loyaltyCard = '/api/rewards/loyalty-card';
  static const String gamesBase =
      '/api/rewards/games'; // /{gameType}/status|play

  // Banners
  static const String banners = '/api/banners';

  // Offer ribbons (admin-managed text offers shown across screens)
  static const String offerRibbons = '/api/offer-ribbons';
}
