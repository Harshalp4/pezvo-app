/// Data model for the post-login "welcome / celebration" popup.
///
/// Mirrors the backend contract for `GET /api/welcome-popup` → `data`.
/// Every field is defensively parsed so a malformed payload never throws.
class WelcomePopupData {
  final bool show;
  final String title;
  final String message;
  final String emoji;
  final String imageUrl;
  final String celebration; // "confetti" | "balloons" | "none"
  final String rewardText;
  final String couponCode;
  final String buttonLabel;
  final String buttonAction; // "dismiss" | "offers" | "book"

  const WelcomePopupData({
    required this.show,
    required this.title,
    required this.message,
    required this.emoji,
    required this.imageUrl,
    required this.celebration,
    required this.rewardText,
    required this.couponCode,
    required this.buttonLabel,
    required this.buttonAction,
  });

  bool get hasImage => imageUrl.trim().isNotEmpty;
  bool get hasReward => rewardText.trim().isNotEmpty;
  bool get hasCoupon => couponCode.trim().isNotEmpty;

  factory WelcomePopupData.fromJson(Map<String, dynamic> json) {
    String str(String key, [String fallback = '']) {
      final value = json[key];
      if (value == null) return fallback;
      return value.toString();
    }

    return WelcomePopupData(
      show: json['show'] == true,
      title: str('title'),
      message: str('message'),
      emoji: str('emoji', '\u{1F389}'), // 🎉
      imageUrl: str('imageUrl'),
      celebration: str('celebration', 'none'),
      rewardText: str('rewardText'),
      couponCode: str('couponCode'),
      buttonLabel: str('buttonLabel', 'Got it'),
      buttonAction: str('buttonAction', 'dismiss'),
    );
  }
}
