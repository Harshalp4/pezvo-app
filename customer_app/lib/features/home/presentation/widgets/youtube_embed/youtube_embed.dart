import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'youtube_embed_io.dart'
    if (dart.library.js_interop) 'youtube_embed_web.dart'
    as impl;

/// A plain YouTube embed (the same iframe the admin preview uses): muted
/// autoplay, inline, looping, no controls. It needs no player script, so it
/// can't lose the video when the popup redraws. Sound is switched with the
/// embed's own postMessage commands.
abstract class YouTubeEmbed {
  factory YouTubeEmbed({
    required String videoId,
    required VoidCallback onLoaded,
  }) = impl.PlatformYouTubeEmbed;

  Widget build(BuildContext context);
  Future<void> setMuted(bool muted);
  void dispose();
}

/// The embed address. [origin] is the website the player says it is on;
/// YouTube refuses to play (error 152/153) without one.
String youTubeEmbedUrl(String videoId, String origin) {
  final q = <String, String>{
    'autoplay': '1',
    'mute': '1',
    'playsinline': '1',
    'loop': '1',
    'playlist': videoId, // loop only works with a playlist of itself
    'controls': '0',
    'disablekb': '1',
    'fs': '0',
    'rel': '0',
    'iv_load_policy': '3',
    'modestbranding': '1',
    'enablejsapi': '1',
    'origin': origin,
    'widget_referrer': origin,
  };
  return Uri.https('www.youtube-nocookie.com', '/embed/$videoId', q).toString();
}

/// postMessage body the YouTube embed understands.
String youTubeCommand(String func) =>
    jsonEncode({'event': 'command', 'func': func, 'args': const []});
