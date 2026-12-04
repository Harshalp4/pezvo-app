// Google's official sign-in button on web (the only way to get an ID token
// there); nothing on mobile, where our own round button is used.
export 'google_web_button_stub.dart'
    if (dart.library.js_interop) 'google_web_button_web.dart';
