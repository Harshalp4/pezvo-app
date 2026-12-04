class ApiConstants {
  // Auto-switches: debug builds use local IP, release builds use Render.
  // Override at build time: flutter run --dart-define=API_BASE_URL=https://custom-url.com
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.pezvo.com',
  );

  // Auth
  static const String sendOtp = '/api/auth/send-otp';
  static const String login = '/api/auth/login';
  static const String register = '/api/auth/register';

  // Staff auth (email OTP) — riders & facility staff registered by admin.
  static const String staffSendOtp = '/api/auth/staff/send-otp';
  static const String staffVerify = '/api/auth/staff/verify';
  static const String authRefresh = '/api/auth/refresh';
  static const String authLogout = '/api/auth/logout';

  // Users
  static const String usersMe = '/api/users/me';
  static const String fcmToken = '/api/users/me/fcm-token';

  // Rider - Pickup Assignments
  static const String riderPickupAssignments = '/api/rider/pickup-assignments';
  static String riderPickupAssignment(String id) =>
      '/api/rider/pickup-assignments/$id';
  static String riderPickupAccept(String id) =>
      '/api/rider/pickup-assignments/$id/accept';
  static String riderPickupArrive(String id) =>
      '/api/rider/pickup-assignments/$id/arrive';
  static String riderPickupVerifyOtp(String id) =>
      '/api/rider/pickup-assignments/$id/verify-otp';
  static String riderPickupCollect(String id) =>
      '/api/rider/pickup-assignments/$id/collect';
  static String riderPickupComplete(String id) =>
      '/api/rider/pickup-assignments/$id/complete';
  static String riderPickupPhotos(String id) =>
      '/api/rider/pickup-assignments/$id/photos';

  // Rider - Delivery Assignments
  static const String riderDeliveryAssignments =
      '/api/rider/delivery-assignments';
  static String riderDeliveryAssignment(String id) =>
      '/api/rider/delivery-assignments/$id';
  static String riderDeliveryAccept(String id) =>
      '/api/rider/delivery-assignments/$id/accept';
  static String riderDeliveryArrive(String id) =>
      '/api/rider/delivery-assignments/$id/arrive';
  static String riderDeliveryVerifyOtp(String id) =>
      '/api/rider/delivery-assignments/$id/verify-otp';
  static String riderDeliveryComplete(String id) =>
      '/api/rider/delivery-assignments/$id/complete';

  // Rider - Earnings
  static const String riderEarnings = '/api/rider/earnings';

  // Facility
  static const String facilityOrders = '/api/facility/orders';
  static String facilityOrder(String id) => '/api/facility/orders/$id';
  static String facilityOrderStatus(String id) =>
      '/api/facility/orders/$id/status';
  static const String facilityScan = '/api/facility/scan';

  // Shared Preferences Keys
  static const String jwtTokenKey = 'jwt_token';
  static const String refreshTokenKey = 'refresh_token';
}
