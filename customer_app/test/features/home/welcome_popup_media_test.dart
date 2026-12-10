import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:pezvo_app/features/home/data/welcome_popup_service.dart';
import 'package:pezvo_app/features/home/domain/models/welcome_popup_data.dart';
import 'package:pezvo_app/features/home/presentation/providers/welcome_popup_provider.dart';
import 'package:pezvo_app/features/home/presentation/widgets/welcome_popup.dart';
import 'package:pezvo_app/features/home/presentation/widgets/welcome_popup_media.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _QuietService extends WelcomePopupService {
  _QuietService() : super(dio: Dio());
  @override
  Future<void> ack() async {}
}

/// In-memory video player so tests never touch the native plugin.
class _FakeVideoPlatform extends VideoPlayerPlatform {
  _FakeVideoPlatform({this.fail = false});
  final bool fail;
  final List<double> volumes = [];
  bool playing = false;
  bool looping = false;
  final _events = <int, StreamController<VideoEvent>>{};
  int _next = 1;

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _next++;
    _events[id] = StreamController<VideoEvent>();
    scheduleMicrotask(() {
      if (fail) {
        _events[id]!.addError(
          PlatformException(code: 'bad', message: 'no video'),
        );
      } else {
        _events[id]!.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 6),
            size: const Size(1280, 720),
          ),
        );
      }
    });
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async => _events.remove(playerId)?.close();

  @override
  Future<void> setLooping(int playerId, bool looping) async =>
      this.looping = looping;

  @override
  Future<void> play(int playerId) async => playing = true;

  @override
  Future<void> pause(int playerId) async => playing = false;

  @override
  Future<void> setVolume(int playerId, double volume) async =>
      volumes.add(volume);

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(key: ValueKey('fake-video-view'), color: Colors.black);
}

class _FakeYouTube {
  String? videoId;
  VoidCallback? onPlaying;
  VoidCallback? onError;
  final List<bool> mutedCalls = [];
  bool disposed = false;

  WelcomeYouTubePlayer create({
    required String videoId,
    required VoidCallback onPlaying,
    required VoidCallback onError,
  }) {
    this.videoId = videoId;
    this.onPlaying = onPlaying;
    this.onError = onError;
    return _FakeYouTubePlayer(this);
  }
}

class _FakeYouTubePlayer implements WelcomeYouTubePlayer {
  _FakeYouTubePlayer(this.owner);
  final _FakeYouTube owner;

  @override
  Widget build(BuildContext context) =>
      const ColoredBox(key: ValueKey('fake-youtube-view'), color: Colors.red);

  @override
  Future<void> setMuted(bool muted) async => owner.mutedCalls.add(muted);

  @override
  void dispose() => owner.disposed = true;
}

WelcomePopupData _data(Map<String, dynamic> extra) =>
    WelcomePopupData.fromJson({
      'show': true,
      'title': 'Welcome to Pezvo, Riya!',
      'message': 'We pick up and bring back your clothes.',
      'emoji': '🧺',
      'celebration': 'none',
      'rewardText': '',
      'couponCode': '',
      'buttonLabel': 'Book my first pickup',
      'buttonAction': 'dismiss',
      ...extra,
    });

Future<void> _pump(
  WidgetTester tester,
  WelcomePopupData data, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        welcomePopupServiceProvider.overrideWithValue(_QuietService()),
      ],
      child: MaterialApp(home: Scaffold(body: WelcomePopup(data: data))),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late VideoPlayerPlatform original;
  setUp(() => original = VideoPlayerPlatform.instance);
  tearDown(() => VideoPlayerPlatform.instance = original);

  group('payload parsing', () {
    test('older server: imageUrl means picture, nothing means none', () {
      expect(_data({'imageUrl': 'https://x/p.jpg'}).mediaType, 'image');
      expect(_data({}).mediaType, 'none');
    });

    test('new fields parsed', () {
      final d = _data({
        'mediaType': 'youtube',
        'youtubeUrl': 'https://youtu.be/dQw4w9WgXcQ',
        'youtubeId': 'dQw4w9WgXcQ',
        'youtubeThumbnailUrl':
            'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      });
      expect(d.isYouTube, isTrue);
      expect(d.youtubeWatchUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
    });
  });

  testWidgets('none shows the emoji', (tester) async {
    await _pump(tester, _data({'mediaType': 'none', 'imageUrl': ''}));
    expect(find.text('🧺'), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-media-image')), findsNothing);
  });

  testWidgets('picture shows the image', (tester) async {
    await _pump(
      tester,
      _data({'mediaType': 'image', 'imageUrl': 'https://x/p.jpg'}),
    );
    expect(find.byKey(const ValueKey('welcome-media-image')), findsOneWidget);
  });

  testWidgets('video plays muted on a loop, tap turns sound on', (
    tester,
  ) async {
    final fake = _FakeVideoPlatform();
    VideoPlayerPlatform.instance = fake;
    await _pump(
      tester,
      _data({'mediaType': 'video', 'videoUrl': 'https://x/clip.mp4'}),
    );

    expect(find.byKey(const ValueKey('welcome-media-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
    expect(fake.playing, isTrue);
    expect(fake.looping, isTrue);
    expect(fake.volumes.last, 0);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('welcome-media-video')));
    await tester.pump();
    expect(fake.volumes.last, 1);
    expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
  });

  testWidgets('video that fails falls back to the emoji', (tester) async {
    VideoPlayerPlatform.instance = _FakeVideoPlatform(fail: true);
    await _pump(
      tester,
      _data({'mediaType': 'video', 'videoUrl': 'https://x/broken.mp4'}),
    );
    expect(
      find.byKey(const ValueKey('welcome-media-video-failed')),
      findsOneWidget,
    );
    expect(find.text('🧺'), findsOneWidget);
  });

  testWidgets('video that fails with a cover shows the cover', (tester) async {
    VideoPlayerPlatform.instance = _FakeVideoPlatform(fail: true);
    await _pump(
      tester,
      _data({
        'mediaType': 'video',
        'videoUrl': 'https://x/broken.mp4',
        'coverImageUrl': 'https://x/cover.jpg',
      }),
    );
    expect(find.byKey(const ValueKey('welcome-media-image')), findsOneWidget);
  });

  group('YouTube plays inside the popup', () {
    late _FakeYouTube yt;
    late List<Uri> opened;
    late WelcomeYouTubePlayerFactory beforeFactory;
    late WelcomeLinkOpener beforeOpener;
    late Duration beforeTimeout;

    setUp(() {
      yt = _FakeYouTube();
      opened = [];
      beforeFactory = WelcomePopupYouTube.playerFactory;
      beforeOpener = WelcomePopupMediaLink.opener;
      beforeTimeout = WelcomePopupYouTube.loadTimeout;
      WelcomePopupYouTube.playerFactory = yt.create;
      WelcomePopupMediaLink.opener = (u) async {
        opened.add(u);
        return true;
      };
    });
    tearDown(() {
      WelcomePopupYouTube.playerFactory = beforeFactory;
      WelcomePopupMediaLink.opener = beforeOpener;
      WelcomePopupYouTube.loadTimeout = beforeTimeout;
    });

    final ytData = {
      'mediaType': 'youtube',
      'youtubeUrl': 'https://youtu.be/dQw4w9WgXcQ',
      'youtubeId': 'dQw4w9WgXcQ',
      'youtubeThumbnailUrl':
          'https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
    };

    testWidgets(
      'loads muted, plays inline, tap toggles sound, never redirects',
      (tester) async {
        await _pump(tester, _data(ytData));
        expect(yt.videoId, 'dQw4w9WgXcQ');
        expect(
          find.byKey(const ValueKey('welcome-media-youtube-loading')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('welcome-media-image')),
          findsOneWidget,
        ); // thumbnail while loading

        yt.onPlaying!();
        await tester.pump();
        expect(
          find.byKey(const ValueKey('welcome-media-youtube')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('fake-youtube-view')), findsOneWidget);
        expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
        expect(yt.mutedCalls, isEmpty); // starts muted by params

        await tester.tap(
          find.byKey(const ValueKey('welcome-media-youtube-tap')),
        );
        await tester.pump();
        expect(yt.mutedCalls.last, isFalse);
        expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('welcome-media-youtube-tap')),
        );
        await tester.pump();
        expect(yt.mutedCalls.last, isTrue);

        expect(opened, isEmpty); // tapping the video never opens YouTube
        expect(find.byKey(const ValueKey('welcome-media-link')), findsNothing);
      },
    );

    testWidgets("embed error shows the picture and Can't play here", (
      tester,
    ) async {
      await _pump(tester, _data(ytData));
      yt.onError!();
      await tester.pump();
      expect(
        find.byKey(const ValueKey('welcome-media-youtube-failed')),
        findsOneWidget,
      );
      expect(find.text("Can't play here"), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome-media-image')), findsOneWidget);
      expect(yt.disposed, isTrue);

      await tester.tap(find.byKey(const ValueKey('welcome-media-youtube-tap')));
      await tester.pump();
      expect(opened, isEmpty); // no auto-open of YouTube
    });

    testWidgets('nothing plays before the timeout: falls back', (tester) async {
      WelcomePopupYouTube.loadTimeout = const Duration(milliseconds: 500);
      await _pump(tester, _data(ytData));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text("Can't play here"), findsOneWidget);
    });

    testWidgets('https link under the media opens outside the app', (
      tester,
    ) async {
      await _pump(
        tester,
        _data({
          ...ytData,
          'mediaLink': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          'mediaLinkLabel': 'Watch on YouTube',
        }),
      );
      expect(find.text('Watch on YouTube'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('welcome-media-link')));
      await tester.pump();
      expect(
        opened.single.toString(),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
    });
  });

  testWidgets('in-app link under the media opens the app page', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder:
              (_, __) => Scaffold(
                body: WelcomePopup(
                  data: _data({
                    'mediaType': 'image',
                    'imageUrl': 'https://x/p.jpg',
                    'mediaLink': '/home/services/abc',
                    'mediaLinkLabel': 'See offer',
                  }),
                ),
              ),
        ),
        GoRoute(
          path: '/home/services/:id',
          builder: (_, s) => Text('service ${s.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          welcomePopupServiceProvider.overrideWithValue(_QuietService()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('See offer'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('service abc'), findsOneWidget);
  });

  testWidgets('unsafe link is not shown', (tester) async {
    await _pump(
      tester,
      _data({
        'mediaType': 'none',
        'mediaLink': 'javascript:alert(1)',
        'mediaLinkLabel': 'Bad',
      }),
    );
    expect(find.byKey(const ValueKey('welcome-media-link')), findsNothing);
  });

  testWidgets('fits a small phone without overflow', (tester) async {
    VideoPlayerPlatform.instance = _FakeVideoPlatform();
    await _pump(
      tester,
      _data({
        'mediaType': 'video',
        'videoUrl': 'https://x/clip.mp4',
        'rewardText':
            '₹300 added to your Pezvo wallet. Use up to 20% of each order (max ₹75), within 90 days.',
        'couponCode': 'HELLO20',
        'mediaLink': 'https://pezvo.in/offers',
        'mediaLinkLabel': 'See offer',
      }),
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Book my first pickup'), findsOneWidget);
  });
}
