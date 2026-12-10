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

  /// "image" | "video" | "youtube" | "none". Older servers don't send it:
  /// then it is "image" when [imageUrl] is set, else "none".
  final String mediaType;

  /// Cover picture for video / YouTube (falls back to [imageUrl]).
  final String coverImageUrl;
  final String videoUrl;
  final String youtubeUrl;
  final String youtubeId;
  final String youtubeThumbnailUrl;

  /// Optional link shown under the media: https URL or in-app path ("/…").
  final String mediaLink;
  final String mediaLinkLabel;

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
    this.mediaType = 'none',
    this.coverImageUrl = '',
    this.videoUrl = '',
    this.youtubeUrl = '',
    this.youtubeId = '',
    this.youtubeThumbnailUrl = '',
    this.mediaLink = '',
    this.mediaLinkLabel = '',
  });

  bool get hasImage => imageUrl.trim().isNotEmpty;
  bool get isVideo => mediaType == 'video' && videoUrl.trim().isNotEmpty;
  bool get hasMediaLink {
    final l = mediaLink.trim();
    return (l.startsWith('/') && !l.startsWith('//')) ||
        l.startsWith('https://');
  }

  bool get isYouTube => mediaType == 'youtube' && youtubeId.trim().isNotEmpty;

  /// Picture to show while a video loads / if it fails, or behind the play button.
  String get coverOrImage =>
      coverImageUrl.trim().isNotEmpty ? coverImageUrl : imageUrl;

  /// Page that opens when a YouTube popup is tapped.
  String get youtubeWatchUrl =>
      youtubeId.isEmpty
          ? youtubeUrl
          : 'https://www.youtube.com/watch?v=$youtubeId';
  bool get hasReward => rewardText.trim().isNotEmpty;
  bool get hasCoupon => couponCode.trim().isNotEmpty;

  factory WelcomePopupData.fromJson(Map<String, dynamic> json) {
    String str(String key, [String fallback = '']) {
      final value = json[key];
      if (value == null) return fallback;
      return value.toString();
    }

    final imageUrl = str('imageUrl');
    const known = {'image', 'video', 'youtube', 'none'};
    final rawType = str('mediaType').trim().toLowerCase();
    final mediaType =
        known.contains(rawType)
            ? rawType
            : (imageUrl.trim().isNotEmpty ? 'image' : 'none');

    return WelcomePopupData(
      show: json['show'] == true,
      title: str('title'),
      message: str('message'),
      emoji: str('emoji', '\u{1F389}'), // 🎉
      imageUrl: imageUrl,
      celebration: str('celebration', 'none'),
      rewardText: str('rewardText'),
      couponCode: str('couponCode'),
      buttonLabel: str('buttonLabel', 'Got it'),
      buttonAction: str('buttonAction', 'dismiss'),
      mediaType: mediaType,
      coverImageUrl: str('coverImageUrl'),
      videoUrl: str('videoUrl'),
      youtubeUrl: str('youtubeUrl'),
      youtubeId: str('youtubeId'),
      youtubeThumbnailUrl: str('youtubeThumbnailUrl'),
      mediaLink: str('mediaLink'),
      mediaLinkLabel: str('mediaLinkLabel'),
    );
  }
}
