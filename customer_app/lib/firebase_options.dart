import 'package:firebase_core/firebase_core.dart'
    show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase project pezvo-c8cd6. These values are public identifiers (not
/// secrets); access is controlled by Firebase rules and the server's
/// service account. Firebase stays off unless ENABLE_FIREBASE=true.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('Firebase is not set up for this platform.');
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyDPiSLCB8UzODtLGwt5PZKgtm6eG8McLkU',
    appId: '1:495449621994:web:fd84aa0998b9e223015e93',
    messagingSenderId: '495449621994',
    projectId: 'pezvo-c8cd6',
    authDomain: 'pezvo-c8cd6.firebaseapp.com',
    storageBucket: 'pezvo-c8cd6.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyA5vp-z7cMevvs7ml2sTUyt9WU_N0oPC78',
    appId: '1:495449621994:android:586f0bebf3ab6d4b015e93',
    messagingSenderId: '495449621994',
    projectId: 'pezvo-c8cd6',
    storageBucket: 'pezvo-c8cd6.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyB82RnedsnHDct9Gua91oHMSbpCEAjYF6A',
    appId: '1:495449621994:ios:9eb88948356deefc015e93',
    messagingSenderId: '495449621994',
    projectId: 'pezvo-c8cd6',
    storageBucket: 'pezvo-c8cd6.firebasestorage.app',
    iosBundleId: 'com.pezvo.customer',
  );

  /// Web Push public key (Cloud Messaging → Web Push certificates).
  static const String webVapidKey =
      'BBHmQyJopHLyyMAX8Gg70JX0jmxk_kSyV8T9qwtnUx7WVwNeJ4vpJT_b3oGiejnl8Rvo-rE3qAnhMNcMX6rTj2s';
}
