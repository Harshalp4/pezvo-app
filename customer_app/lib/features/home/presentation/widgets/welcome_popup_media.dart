import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

/// Picture shown at the top of the welcome popup. Falls back to [fallback]
/// (the emoji badge) when it can't load.
class WelcomePopupImage extends StatelessWidget {
  const WelcomePopupImage({
    super.key,
    required this.url,
    required this.height,
    required this.fallback,
  });

  final String url;
  final double height;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      key: const ValueKey('welcome-media-image'),
      borderRadius: BorderRadius.circular(16),
      child: CachedNetworkImage(
        imageUrl: url,
        width: double.infinity,
        height: height,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => fallback,
        placeholder:
            (_, __) =>
                Container(height: height, color: const Color(0xFFF1F1F1)),
      ),
    );
  }
}

/// Builds the controller for a video URL. Swappable in tests.
typedef WelcomeVideoControllerFactory = VideoPlayerController Function(Uri url);

/// Short video that plays inline, muted, on a loop (like a GIF). Tap to turn
/// the sound on / off. Shows [coverUrl] while loading; if the video can't play
/// it shows the cover, or [fallback] (emoji) when there is no cover.
class WelcomePopupVideo extends StatefulWidget {
  const WelcomePopupVideo({
    super.key,
    required this.url,
    required this.coverUrl,
    required this.height,
    required this.fallback,
  });

  final String url;
  final String coverUrl;
  final double height;
  final Widget fallback;

  /// Tests replace this to avoid the native player.
  static WelcomeVideoControllerFactory controllerFactory =
      (url) => VideoPlayerController.networkUrl(
        url,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );

  @override
  State<WelcomePopupVideo> createState() => _WelcomePopupVideoState();
}

class _WelcomePopupVideoState extends State<WelcomePopupVideo> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  bool _muted = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final uri = Uri.tryParse(widget.url.trim());
    if (uri == null || !uri.hasScheme) {
      setState(() => _failed = true);
      return;
    }
    try {
      final c = WelcomePopupVideo.controllerFactory(uri);
      _controller = c;
      await c.initialize();
      // Muted first: browsers and iOS only autoplay silent video.
      await c.setVolume(0);
      await c.setLooping(true);
      await c.play();
      if (!mounted) return;
      setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggleSound() async {
    final c = _controller;
    if (c == null || !_ready) return;
    final next = !_muted;
    setState(() => _muted = next);
    try {
      await c.setVolume(next ? 0 : 1);
    } catch (_) {}
  }

  Widget _cover() {
    if (widget.coverUrl.trim().isNotEmpty) {
      return WelcomePopupImage(
        url: widget.coverUrl,
        height: widget.height,
        fallback: widget.fallback,
      );
    }
    return _failed
        ? widget.fallback
        : Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F1F1),
            borderRadius: BorderRadius.circular(16),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_failed || !_ready || c == null) {
      return KeyedSubtree(
        key: ValueKey(
          _failed
              ? 'welcome-media-video-failed'
              : 'welcome-media-video-loading',
        ),
        child: _cover(),
      );
    }
    final size = c.value.size;
    return GestureDetector(
      key: const ValueKey('welcome-media-video'),
      onTap: _toggleSound,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: double.infinity,
          height: widget.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: size.width > 0 ? size.width : 16,
                  height: size.height > 0 ? size.height : 9,
                  child: VideoPlayer(c),
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Semantics(
                  button: true,
                  label: _muted ? 'Turn sound on' : 'Turn sound off',
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _muted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens a link. Swappable in tests.
typedef WelcomeLinkOpener = Future<bool> Function(Uri url);

/// YouTube video shown as its picture with a play button. Tapping opens the
/// video in the YouTube app (or browser). We deliberately don't embed the
/// YouTube player: YouTube refuses many in-app WebView embeds, inline
/// autoplay in a WebView is unreliable on iOS, and it would add a native
/// WebView to the app for one popup.
class WelcomePopupYouTube extends StatelessWidget {
  const WelcomePopupYouTube({
    super.key,
    required this.watchUrl,
    required this.thumbnailUrl,
    required this.height,
  });

  final String watchUrl;
  final String thumbnailUrl;
  final double height;

  static WelcomeLinkOpener opener =
      (url) => launchUrl(url, mode: LaunchMode.externalApplication);

  Future<void> _open() async {
    final uri = Uri.tryParse(watchUrl);
    if (uri == null) return;
    try {
      await opener(uri);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Play video on YouTube',
      child: GestureDetector(
        key: const ValueKey('welcome-media-youtube'),
        onTap: _open,
        child: Stack(
          alignment: Alignment.center,
          children: [
            thumbnailUrl.trim().isNotEmpty
                ? WelcomePopupImage(
                  url: thumbnailUrl,
                  height: height,
                  fallback: Container(
                    height: height,
                    decoration: BoxDecoration(
                      color: const Color(0xFF111827),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                )
                : Container(
                  height: height,
                  decoration: BoxDecoration(
                    color: const Color(0xFF111827),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
            Container(
              width: 60,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFFFF0000),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 30,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
