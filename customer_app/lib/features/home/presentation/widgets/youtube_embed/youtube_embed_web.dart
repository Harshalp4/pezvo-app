import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'youtube_embed.dart';

/// Web: an iframe placed in the page. Taps never reach it
/// (pointer-events: none), so YouTube's title or logo can't open a link.
class PlatformYouTubeEmbed implements YouTubeEmbed {
  PlatformYouTubeEmbed({
    required String videoId,
    required VoidCallback onLoaded,
  }) : _viewType = 'pezvo-welcome-youtube-${_count++}' {
    final origin = web.window.location.origin;
    _frame =
        web.HTMLIFrameElement()
          ..src = youTubeEmbedUrl(videoId, origin)
          ..allow = 'autoplay; encrypted-media; picture-in-picture'
          ..referrerPolicy = 'strict-origin-when-cross-origin';
    _frame.style
      ..border = '0'
      ..width = '100%'
      ..height = '100%'
      ..pointerEvents = 'none';
    _frame.onload = ((web.Event _) => onLoaded()).toJS;
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int _) => _frame,
    );
  }

  static int _count = 0;
  final String _viewType;
  late final web.HTMLIFrameElement _frame;

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);

  @override
  Future<void> setMuted(bool muted) async {
    _frame.contentWindow?.postMessage(
      youTubeCommand(muted ? 'mute' : 'unMute').toJS,
      '*'.toJS,
    );
    if (!muted) {
      _frame.contentWindow?.postMessage(
        '{"event":"command","func":"setVolume","args":[100]}'.toJS,
        '*'.toJS,
      );
    }
  }

  @override
  void dispose() {}
}
