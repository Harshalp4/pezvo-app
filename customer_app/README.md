# Pezvo customer app

A separate Flutter copy of the current Presso customer app, with Pezvo branding and a focused first round of usability improvements. The source app and its uncommitted changes are preserved.

- **App name:** Pezvo
- **Android / iOS identifier:** `com.pezvo.customer` (proposed; registration is still required)
- **Version:** `1.0.0+1`
- **Brand:** deep teal, aqua, warm ivory, champagne gold; bundled Rubik fonts; existing Pezvo logo.
- **Main navigation:** Home, Services, Orders, Account.
- **Status:** working development copy and offline preview. Not a published or production-certified app.

Read [the audit](docs/APP-AUDIT.md), [coverage](docs/AUDIT-COVERAGE.md), and [release setup](docs/RELEASE-SETUP.md).

## Preview without a backend

```sh
flutter pub get
flutter run
```

With no `API_BASE_URL`, the main entry point opens a clearly labelled offline design preview. It sends no orders, payments, account requests, analytics, or notifications. Only care preferences are saved locally. Its pickup steps and tracking data are explicitly simulated.

For a browser preview:

```sh
flutter run -d chrome -t lib/main_preview.dart
```

The preview shares the actual home view, navigation, theme, and preferences sheet with the connected app. The simplified preview booking flow is a design demonstration; the connected app retains its existing slot → address → summary screens.

## Connect the complete mobile app

Copy `config/pezvo.example.json` to your own local configuration file, fill in the Pezvo staging API and real public integration settings, then:

```sh
flutter run --dart-define-from-file=config/pezvo.local.json
```

Use a compatible Pezvo API deployment or explicitly provision the existing backend for Pezvo. Merely changing a hostname does not create brand isolation. Authentication, prices, order writes, support, terms, push, and store links need a coordinated backend setup.

The copy contains the original service selection, treatment and garment flows, saved addresses, ordering, tracking, invoices, rewards, referrals, account editing/deletion, support, and optional assistant code. Online Razorpay checkout was removed from the copied summary: its inherited key was a placeholder and the dormant callbacks did not verify or submit payment references. The existing pay-later pickup workflow remains.

## Verification

```sh
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
flutter build web --release -t lib/main_preview.dart
```

The inherited code still has informational lint/deprecation findings; see `docs/analyze-final.txt`. Review the audit's validation table for actual results and untested release conditions.

Source provenance is recorded in `docs/source-fingerprint.json` using SHA-256 hashes of the original `lib`, `test`, and `assets` files. No original source files were edited for this fork.
