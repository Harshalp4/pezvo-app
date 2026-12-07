# pezvo_operations

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Which API the app uses

Set in one place, `lib/core/config/api_env.dart`:

| How you run it | API |
|---|---|
| `flutter run` (debug) | Local API on this machine: `http://localhost:5181`, or `http://10.0.2.2:5181` on the Android emulator |
| `flutter build apk / appbundle / ipa / web` (release) | Live API `https://api.pezvo.in`, always. A local address passed at build time is ignored |
| Debug, switched to Live | Use the **API: Local** switch on the login screen (debug builds only) to switch to Live. It is remembered |
| Real phone in debug | `flutter run --dart-define=API_BASE_URL=http://<your laptop's Wi-Fi IP>:5181` |

