# Verification — 21 November 2026

| Check | Result |
|---|---|
| `flutter analyze --no-pub --no-fatal-infos` | 0 errors, 0 warnings; 295 informational findings remain in inherited code |
| `flutter test --no-pub` | 36 tests passed |
| `flutter build web --release --no-pub -t lib/main_preview.dart` | Passed |
| Android debug build of complete `lib/main.dart` | Passed; opens offline preview without API configuration |
| Original app preservation | SHA-256 comparison: all 174 captured source/test/asset files unchanged |
| New home layout | Passed at 375×812, 812×375 and 768×1024; light/dark; 1×, 2×, 3.2× text |
| Reduced-motion home/layout | Exercised in widget tests |
| Visible home accessibility guideline tests | Android touch-target size, labels and light-mode text contrast passed |
| Native widget screenshots | Generated and compared: `screenshots/home-light.png`, `home-dark.png` |
| Actual browser rendering | Inspected at 390×844 and normal desktop panel width |
| Browser sample pickup journey | Time selection → sample address → review → explicit “no booking” completion passed |
| Source branding scan | No Presso names, inherited Maps keys, placeholder Razorpay key or invented Pezvo web domains remain in mobile Dart/native source |

The APK is a locally debug-signed preview, not a store release. The complete connected app is included in source, but no Pezvo backend was configured and no live booking, OTP, charge, notification, email or external message was sent.

The Android build reports upstream Kotlin/deprecated-API notices. Those are dependency maintenance work, not hidden build failures. Real Android/iOS device testing, TalkBack/VoiceOver, every inherited screen, API isolation, live prices, order creation, payments, invoices, notification deep links and release signing remain unverified. See `APP-AUDIT.md` and `RELEASE-SETUP.md`.

The screenshots are Flutter widget renders of the actual new home; they are not photographs of an installed device. The browser preview uses the same home, navigation, theme and preferences sheet, while its booking and tracking screens deliberately simulate data.
