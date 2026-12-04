# Pezvo integration and release setup

The copy is separate at the app/package level. A Pezvo server, OAuth registration, signing identity, merchant configuration, and store listing have not been created or published.

## 1. Backend and brand ownership

Set `API_BASE_URL` to a verified Pezvo staging deployment. Test authentication, OTP sender branding, catalogue, zones, addresses, slots, order creation, order updates, invoices, rewards, cancellation, account deletion, and consent versioning. The API response contracts are inherited from Presso.

If the backend is shared, introduce explicit brand scoping and verify customer, order, promotion, price, notification, invoice, and analytics isolation. Do not simply point this app at production and assume data separation. Reset the new app's minimum/recommended build config: this fork starts at build 1, while the original app is build 34.

Provide real support contacts, legal URLs, store URLs, service terms, GST/business details if applicable, UPI merchant details if used, and service-zone pricing. The blank entries in the example configuration are intentional.

Compile-time values are visible in a mobile binary. Do not put private API, signing, or payment secrets in `--dart-define` files.

## 2. Android

`applicationId`, namespace, and `MainActivity` package use `com.pezvo.customer`. The app label and icons are Pezvo. The original keystore and `key.properties` were excluded. Debug builds use local debug signing; they are not store releases.

Register the proposed package ID before publication. Provision a Pezvo signing/upload key and an appropriate private `android/key.properties`. The inherited release configuration falls back to debug signing when no key is supplied, so verify signing before any release upload. No Play Console entry has been created.

## 3. iOS

Bundle identifiers use `com.pezvo.customer`; the inherited development team, Google configuration, and OAuth URL registration were removed. Select the proper Apple development team, register the app ID, provision capabilities, and verify associated sign-in and notification settings. No archive, device signing, TestFlight upload, or App Store submission is included in this task.

## 4. Optional sign-in and push

Email/phone authentication code is retained and needs a working API. Google buttons appear only when `GOOGLE_SERVER_CLIENT_ID` is configured. For iOS Google login, supply `GOOGLE_IOS_CLIENT_ID` and register its reverse client URL scheme. Enable Apple only after configuring its app ID/server audience, using `ENABLE_APPLE_SIGN_IN=true`.

Push is off by default. Generate `lib/firebase_options.dart` for the Pezvo Firebase app and add its matching native configuration files. Then set `ENABLE_FIREBASE=true`. The Android Google Services plugin is applied only when its configuration file exists. Requesting notification permission is an explicit action in Account → Notifications; it no longer prompts on startup.

Maps continue to use the inherited Flutter Map/OpenStreetMap flow. The original unused Google Maps API keys were removed. Review third-party tile/geocoding usage, rate limits, and attribution before launch.

## 5. Payments

The Pezvo summary only confirms a pickup with payment after item/price confirmation. No online Razorpay checkout is enabled. To add it, implement a server-created payment order, signature/webhook verification, authoritative amount calculation, durable idempotency, and recovery when payment succeeds but order confirmation fails. Test these on merchant test credentials before enabling a customer-facing payment action.

The inherited UPI QR flow is retained behind server-configured merchant details. It is not proof of settlement; the server must remain authoritative. Review the external QR image dependency before production.

## 6. Required device acceptance

Use a Pezvo staging account on a real Android device and iPhone. Complete guest browsing, login, profile setup, pickup, itemised order, care notes, coupon/coins, reschedule/cancel, tracking, invoice sharing, notification open, logout, and account deletion. Include denial of location/notification access, slow/offline networks, a full slot, an unserviceable address, expired sessions, text scaling, TalkBack, and VoiceOver.

Do not treat the offline preview, widget tests, or a successful build as completed live-service acceptance testing.
