import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import 'youtube_embed.dart';

/// The website the in-app player says it is on (YouTube needs one).
const _origin = 'https://app.pezvo.in';

/// iOS / Android: a small web view holding the YouTube iframe. Inline,
/// muted autoplay is allowed without a tap. The page can't navigate away,
/// so nothing opens YouTube.
class PlatformYouTubeEmbed implements YouTubeEmbed {
  PlatformYouTubeEmbed({
    required String videoId,
    required VoidCallback onLoaded,
  }) {
    final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }
    _controller =
        WebViewController.fromPlatformCreationParams(params)
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.black)
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageFinished: (_) {
                onLoaded();
                // iOS web views sometimes hold muted autoplay; ask the
                // embed to play once it has had time to start.
                for (final ms in const [1500, 3500]) {
                  Future.delayed(Duration(milliseconds: ms), _play);
                }
              },
              onNavigationRequest: (r) {
                // Our page and the YouTube frame inside it may load;
                // anything else (a tapped YouTube link) is blocked.
                if (r.url.startsWith(_origin) ||
                    r.url.startsWith('about:') ||
                    !r.isMainFrame) {
                  return NavigationDecision.navigate;
                }
                return NavigationDecision.prevent;
              },
            ),
          );
    final android = _controller.platform;
    if (android is AndroidWebViewController) {
      android.setMediaPlaybackRequiresUserGesture(false);
    }
    _controller.loadHtmlString(_html(videoId), baseUrl: _origin);
  }

  late final WebViewController _controller;
  bool _disposed = false;

  Future<void> _play() async {
    if (_disposed) return;
    final cmd = youTubeCommand('playVideo').replaceAll("'", "\\'");
    try {
      await _controller.runJavaScript(
        "document.getElementById('p').contentWindow.postMessage('$cmd','*');",
      );
    } catch (_) {}
  }

  static String _html(String videoId) => '''
<!doctype html><html><head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
iframe{position:absolute;inset:0;width:100%;height:100%;border:0;pointer-events:none}</style>
</head><body>
<iframe id="p" src="${youTubeEmbedUrl(videoId, _origin)}"
 allow="autoplay; encrypted-media; picture-in-picture"
 referrerpolicy="strict-origin-when-cross-origin"></iframe>
</body></html>''';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: WebViewWidget(controller: _controller, gestureRecognizers: const {}),
  );

  @override
  Future<void> setMuted(bool muted) async {
    final cmd = youTubeCommand(muted ? 'mute' : 'unMute');
    try {
      await _controller.runJavaScript(
        "var f=document.getElementById('p');"
        "f.contentWindow.postMessage('${cmd.replaceAll("'", "\\'")}','*');"
        "${muted ? '' : "f.contentWindow.postMessage('{\"event\":\"command\",\"func\":\"setVolume\",\"args\":[100]}','*');"}",
      );
    } catch (e) {
      debugPrint('YouTube sound toggle failed: $e');
    }
  }

  @override
  void dispose() => _disposed = true;
}
