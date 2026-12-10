import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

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

/// Opens an outside link. Swappable in tests.
typedef WelcomeLinkOpener = Future<bool> Function(Uri url);

/// A YouTube player shown in the popup. The real one is an inline
/// youtube-nocookie iframe; tests swap in a fake via
/// [WelcomePopupYouTube.playerFactory].
abstract class WelcomeYouTubePlayer {
  Widget build(BuildContext context);
  Future<void> setMuted(bool muted);
  void dispose();
}

typedef WelcomeYouTubePlayerFactory =
    WelcomeYouTubePlayer Function({
      required String videoId,
      required VoidCallback onPlaying,
      required VoidCallback onError,
    });

/// Real player: youtube_player_iframe (WebView on iOS/Android, iframe on
/// web) on youtube-nocookie.com. Muted autoplay, inline, no controls, no
/// related videos from other channels, no annotations. We loop it ourselves
/// (YouTube's loop flag needs a playlist). Touches never reach the iframe
/// (pointer-events: none), so YouTube's title / logo can't open a link.
class _IframeYouTubePlayer implements WelcomeYouTubePlayer {
  _IframeYouTubePlayer({
    required String videoId,
    required this.onPlaying,
    required this.onError,
  }) : _controller = YoutubePlayerController(
         params: const YoutubePlayerParams(
           mute: true,
           showControls: false,
           showFullscreenButton: false,
           enableKeyboard: false,
           enableCaption: false,
           showVideoAnnotations: false,
           strictRelatedVideos: true,
           playsInline: true,
           loop: false,
           pointerEvents: PointerEvents.none,
         ),
       ) {
    _sub = _controller.listen((v) {
      if (v.error != YoutubeError.none) {
        _fail();
        return;
      }
      switch (v.playerState) {
        case PlayerState.playing:
          if (!_playing) {
            _playing = true;
            onPlaying();
          }
        case PlayerState.ended:
          // Loop like a GIF.
          _controller.seekTo(seconds: 0, allowSeekAhead: true);
          _controller.playVideo();
        default:
          break;
      }
    });
    _controller.loadVideoById(videoId: videoId);
  }

  final YoutubePlayerController _controller;
  final VoidCallback onPlaying;
  final VoidCallback onError;
  StreamSubscription<YoutubePlayerValue>? _sub;
  bool _playing = false;
  bool _failed = false;

  void _fail() {
    if (_failed) return;
    _failed = true;
    onError();
  }

  @override
  Widget build(BuildContext context) => YoutubePlayer(
    controller: _controller,
    aspectRatio: 16 / 9,
    backgroundColor: Colors.transparent,
    enableFullScreenOnVerticalDrag: false,
  );

  @override
  Future<void> setMuted(bool muted) async {
    if (muted) {
      await _controller.mute();
    } else {
      await _controller.unMute();
      await _controller.setVolume(100);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _controller.close();
  }
}

/// YouTube video that plays INSIDE the popup: muted, on a loop, inline.
/// Tapping it only turns the sound on / off; it never opens YouTube.
/// While it loads (and if it can't play, e.g. the owner disabled embedding)
/// the video's picture is shown; on failure with a small "Can't play here".
class WelcomePopupYouTube extends StatefulWidget {
  const WelcomePopupYouTube({
    super.key,
    required this.videoId,
    required this.thumbnailUrl,
    required this.height,
  });

  final String videoId;
  final String thumbnailUrl;
  final double height;

  /// Give up and show the picture if nothing plays within this time.
  static Duration loadTimeout = const Duration(seconds: 15);

  static WelcomeYouTubePlayerFactory playerFactory =
      ({required videoId, required onPlaying, required onError}) =>
          _IframeYouTubePlayer(
            videoId: videoId,
            onPlaying: onPlaying,
            onError: onError,
          );

  @override
  State<WelcomePopupYouTube> createState() => _WelcomePopupYouTubeState();
}

class _WelcomePopupYouTubeState extends State<WelcomePopupYouTube> {
  WelcomeYouTubePlayer? _player;
  Timer? _timeout;
  bool _playing = false;
  bool _failed = false;
  bool _muted = true;

  @override
  void initState() {
    super.initState();
    try {
      _player = WelcomePopupYouTube.playerFactory(
        videoId: widget.videoId,
        onPlaying: () {
          _timeout?.cancel();
          if (mounted && !_failed) setState(() => _playing = true);
        },
        onError: _fail,
      );
      _timeout = Timer(WelcomePopupYouTube.loadTimeout, () {
        if (!_playing) _fail();
      });
    } catch (_) {
      _failed = true;
    }
  }

  void _fail() {
    _timeout?.cancel();
    if (!mounted || _failed) return;
    setState(() {
      _failed = true;
      _playing = false;
    });
    _player?.dispose();
    _player = null;
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggleSound() async {
    final p = _player;
    if (p == null || !_playing) return;
    final next = !_muted;
    setState(() => _muted = next);
    try {
      await p.setMuted(next);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final thumb =
        widget.thumbnailUrl.trim().isNotEmpty
            ? WelcomePopupImage(
              url: widget.thumbnailUrl,
              height: widget.height,
              fallback: const SizedBox.shrink(),
            )
            : const SizedBox.shrink();
    final player = _player;

    return ClipRRect(
      key: ValueKey(
        _failed
            ? 'welcome-media-youtube-failed'
            : (_playing
                ? 'welcome-media-youtube'
                : 'welcome-media-youtube-loading'),
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: const Color(0xFF111827),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Picture underneath: visible while loading and if it fails.
            thumb,
            if (player != null && !_failed)
              Opacity(
                opacity: _playing ? 1 : 0,
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: 320,
                    height: 180,
                    child: player.build(context),
                  ),
                ),
              ),
            // Catches every tap so nothing reaches YouTube (no redirect).
            // PointerInterceptor keeps the web iframe from stealing clicks.
            Positioned.fill(
              child: PointerInterceptor(
                child: GestureDetector(
                  key: const ValueKey('welcome-media-youtube-tap'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggleSound,
                ),
              ),
            ),
            if (_failed)
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    "Can't play here",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            if (_playing)
              Positioned(
                right: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Semantics(
                    label: _muted ? 'Sound off. Tap to turn on' : 'Sound on',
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
              ),
          ],
        ),
      ),
    );
  }
}

/// Optional small link under the media ("Watch on YouTube", "See offer").
/// https links open outside the app; paths like /home/services/123 open
/// inside the app. Separate from the media, which never redirects.
class WelcomePopupMediaLink extends StatelessWidget {
  const WelcomePopupMediaLink({
    super.key,
    required this.link,
    required this.label,
    required this.onAppPath,
  });

  final String link;
  final String label;

  /// Called with an in-app path (starts with "/").
  final ValueChanged<String> onAppPath;

  static WelcomeLinkOpener opener =
      (url) => launchUrl(url, mode: LaunchMode.externalApplication);

  Future<void> _open() async {
    final l = link.trim();
    if (l.startsWith('/')) {
      onAppPath(l);
      return;
    }
    final uri = Uri.tryParse(l);
    if (uri == null || uri.scheme != 'https') return;
    try {
      await opener(uri);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return TextButton(
      key: const ValueKey('welcome-media-link'),
      onPressed: _open,
      style: TextButton.styleFrom(
        foregroundColor: const Color(0xFF044F60),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label.isNotEmpty ? label : 'Learn more',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 2),
          const Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}
