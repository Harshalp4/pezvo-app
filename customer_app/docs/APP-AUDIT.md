# Pezvo mobile app — audit and improvement plan

21 November 2026 · Customer app · Source review plus targeted automated checks

## Main finding

The existing Flutter app already covers the important laundry workflows: guest browsing, login, itemised and count-at-pickup booking, addresses, tracking, invoices, rewards, referrals, support, and account deletion. The largest opportunity is to make booking and tracking obvious, reduce interruptions, and make prices and next steps easier to understand.

A separate **`pezvo_app`** copy has been created. It retains the customer-app functionality and adds the first round of changes below. The original `presso_app`, operations app, admin app, and backend have not been modified by this work.

This is a source-based audit across **42 screen/sheet files** and shared app layers, with runtime/widget verification concentrated on the new home, navigation, care preferences, and offline booking demonstration. It is not a complete real-device or live-backend acceptance test. See [the file inventory](AUDIT-COVERAGE.md). No usability score, conversion uplift, or customer research result is claimed.

## Brand direction

The palette comes from the existing Pezvo identity kit, not a new invented identity.

| Role | Colour | Use |
|---|---|---|
| Deep teal | `#044F60` | Main actions, brand, hero background |
| Fresh aqua | `#29B6C4` | Decorative freshness accents; lighter aqua for dark-mode links |
| Warm ivory | `#F7F5EF` | Calm light background |
| Champagne gold | `#D4A35B` | Small premium accents, not small body text on white |
| Ink | `#16363C` | Readable primary text |
| Secondary ink | `#50686C` | Supporting text with stronger contrast than the original hints |

Rubik replaces Poppins using the existing licensed brand files. The existing Pezvo symbol and wordmark are reused. Android and iOS launcher assets are regenerated. Body controls use teal with white, while aqua/gold are used selectively to keep contrast usable.

## Implemented in this copy

| Change | Why it helps | Location |
|---|---|---|
| Home / Services / Orders / Account navigation | Tracking is one tap away; fewer competing primary destinations | `lib/core/router/main_shell.dart`, `app_router.dart` |
| Pickup-first home with one prominent action | A new user can see where to start immediately | `features/home/presentation/widgets/pezvo_home_view.dart` |
| Direct slot → address → summary entry | Customers can book without counting every item | `features/home/presentation/screens/home_screen.dart` |
| Draft booking reminder | Existing selected services/items remain discoverable | New home view |
| Active order before promotional content | A customer's current service takes priority; no banner can hide it on this home | New home view |
| Explicit active-order failure state | Failed refresh is no longer silently presented as “no order” | Home provider and view |
| Correct additional backend active statuses | InProcess, PickupInProgress and ReadyForDelivery no longer disappear from the active filter | Home repository and order-list provider |
| Consistent filtering on every order page | Loading more does not change the meaning of the selected filter; empty filtered pages are traversed | `orders/presentation/providers/order_provider.dart` |
| Care preferences | Delicates, stain inspection, finishing and pickup-call requests can be saved locally | `care_preferences_provider.dart`, `care_preferences_sheet.dart` |
| Care requests shown at review and merged into notes | Staff receive the request without losing free-text instructions; repeated composition does not duplicate it | Order summary and preferences helper |
| Clear “Confirm pickup” action | Distinguishes booking from payment and avoids implying an unknown bill is ₹0 | `order_summary_screen.dart` |
| Removed dormant Razorpay checkout implementation | The inherited UI already exposed only cash/pay-later, but unused code held a placeholder key and incomplete payment-reference handling | Order summary |
| Assistant opened intentionally | No persistent bubble over every form; no automatic microphone start from the new entry | Main app and home |
| No welcome popup or coach-mark overlay on the new home | Customers can book without dismissing interruptions | New home screen |
| No home GPS prompt; address GPS is button-triggered | Location access is requested when useful; manual addresses remain available | Home and address screen |
| Notification opt-in in Notifications | Permission is requested explicitly, instead of on initial startup | FCM service and notifications screen |
| Faster splash routing | Removed the fixed 1.8-second wait before session validation | Splash screen |
| Adaptive home and semantic controls | New navigation, buttons and preferences use native control semantics; home reflows for large text | New view, navigation and sheet |
| No portrait lock; reduced-motion route transitions | Users can rotate the app; new routes respect the OS motion setting | Main and router |
| App identity/config isolation | Separate package, bundle IDs, logos, blank public integration settings, no copied signing keys/Firebase/Google Maps keys | Native platform files and API config |
| No request/response bodies in debug network logs | Avoids logging OTP/customer payloads during development | `core/network/dio_client.dart` |
| Offline preview by default without API settings | Review the design without contacting Presso or inventing a Pezvo production endpoint | `main.dart`, `main_preview.dart`, `preview/` |

The existing catalogue, treatment selection, invoices, rewards, referrals, profile and support screens inherit Pezvo names, fonts and shared theme colours. They have not all received individual layout redesigns. Care preferences currently live on the device and feed the manual checkout; syncing them across devices and applying them through every assistant booking route are follow-up work.

## Required before launch

| Priority | Finding and evidence | Required change / acceptance condition |
|---|---|---|
| P0 | The existing client talks to a Presso API and remotely supplied business settings. App package separation alone does not isolate customers, prices or orders. | Provision Pezvo staging/production or explicit brand tenancy. Verify OTP sender, catalogue, offers, invoice identity, support, notifications and all order writes against Pezvo. |
| P0 | The fork starts at build 1; old remote minimum-build rules could force-lock it. | Give Pezvo independent update/version policy and verified store links. |
| P0 if online payments are added | Original summary has a placeholder Razorpay key; callback payment ID/order ID/signature are not passed into its order request. The original visible payment bar already disabled online checkout. | Keep pay-later until server payment order creation, signature/webhook verification, amount matching and reconciliation are implemented and tested. Never treat a client success callback or QR scan as settlement. |
| P0 | OAuth, Apple app registration, Firebase and signing belong to a specific app identity. | Register the Pezvo IDs, configure native files/audiences, provision signing and test notifications/sign-in on devices. Do not reuse copied Presso project registrations. |
| P0 | Real Pezvo support contacts, privacy/terms URLs, legal business/invoice details and service terms are not supplied by this task. Original support fallback was a dummy phone number. | Populate verified configuration, have the owner review service terms, and test every visible contact/legal link before release. Blank integration defaults are now explicit. |
| P1 | Service selection and home-service providers substitute hardcoded fallback catalogue/prices on request failure. | Show cached prices with a freshness label, or a clear retry state. Never allow an invented fallback service ID/price to be submitted as a live quote. Inspect `service_selection_screen.dart` and `fallback_services.dart`. |
| P1 | Current home active-order lookup only examines the first 10 recent orders. | Add a backend active-orders endpoint or correctly paginated active query. Show multiple active orders with a count; ensure older active work cannot be hidden by newer completed orders. |
| P1 | Draft persistence stores services/counts, but not all treatment, address, slot, coupon and note state. | Persist a versioned draft and revalidate live slot/price/discount availability on resume. Offer discard/continue and prevent stale selections from silently applying. |
| P1 | Submission now has an in-flight UI guard, but no audited server idempotency contract was found in this flow. | Send a durable booking idempotency key and reconcile ambiguous timeouts before retry. Test double taps and “server accepted, response lost.” |
| P1 | Original app has 172 explicit 8–11 point font declarations, fixed-height components and custom GestureDetector controls. | Extend readable text, 48dp control targets, dynamic type, semantics and contrast work across catalogue, OTP, quantity steppers, offers, tracker, invoices and games. The new home passing tests does not certify these older screens. |
| P1 | Multiple repositories/providers turn failures into empty/default data. Home active-order failure is fixed, but savings/rewards/profile still need review. | Distinguish loading, no data, stale cached data and failure. Retain editable state; provide inline retry with useful recovery text. |
| P1 | Address validation, slot capacity, terms, final invoice and cancellation are backend-dependent. | Complete staging device acceptance across success, denial, out-of-zone, slot-full, expired-session and retry cases. |
| P2 | Client status vocabulary differs across home/history/tracker/detail; some progress fields are not provided by order-list responses. | Publish one shared status contract and next-action mapping. This copy adds safe home labels and corrects active-filter coverage; unify all remaining views. |
| P2 | Legacy rewards games, promotional widgets and automatic effects remain in their feature screens. | Keep rewards optional under Account; review motion/pause controls and remove any unsupported savings or marketing claims. |
| P2 | Old visual variants and unused components remain, with informational analyzer/deprecation findings. | Delete dead screens only after route/dependency review, consolidate components, and address deprecations in a separate cleanup. |
| P2 | External QR generation, map tiles and postcode lookup are called directly. | Review reliability, caching, service terms and the exact data sent; prefer on-device QR rendering for merchant payment data. |

## Flow-by-flow UX recommendations

| Area | Existing strengths | Next improvement |
|---|---|---|
| First launch / onboarding | Guest catalogue exists; secure tokens and profile restoration exist | Offer “Explore services” prominently and ask for login only when needed. Replace a long tour with short contextual help. |
| Email / phone / social login | Multiple auth paths and resend/error handling | One clear primary method; label social controls; support OTP paste/autofill; make retry countdown and account recovery obvious. Remove duplicate/dead auth layouts after validation. |
| Home | Active-order and quick-pickup capabilities already existed | The new home reorganises these. Next: show the actual default address and service availability, with explicit permission and no misleading coverage promise. |
| Catalogue | Service categories, item pricing and treatment choices exist | Add garment/service search, show price units and what's included, and use one consistent Add control. Label variable quotes clearly. |
| Garment / treatment selection | Optional counting and specialist treatment support | Progressive disclosure: optional quantity first, specialist treatment only where relevant; keep a running estimate visible and explain why it can change. |
| Pickup scheduling | Scheduled and ASAP flows exist | Show actual capacity, next available window and timezone; explain ASAP as a request rather than a guaranteed pickup time. |
| Address / saved addresses | Manual entry, map and saved addresses exist | Prefill the default address, keep manual entry as a first-class option, validate serviceability before the final review, and show a clear reason for rejection. |
| Review / coupons / coins | Server-configured terms and discount logic exist | Keep one readable total/estimate block, show all fees, clarify coin-to-rupee value, and explain invalid coupons beside the field. |
| Confirmation | Booking and invoice details exist | Show “what happens next,” pickup window, edit/cancel deadlines and help. Avoid distracting celebration before the user can verify the booking. |
| Tracking / order detail / photos | Status, pickup photos and operational OTP support exist | Use a common timeline, actual last-updated time, next action and honest ETA. Clearly explain when to share pickup/delivery OTPs. |
| History / invoice | Search/filter concepts, pagination and invoice sharing exist | Filters now remain consistent across pages. Next: add stable rebook using live service IDs and review any changed price/treatment before confirmation. |
| Rewards / savings / referrals | Coins, coupons, milestones and referrals exist | Keep monetary benefits understandable; show expiry and redemption constraints; make play optional and stop mixing it with essential order tasks. |
| Account / support / student verification | Address management, help, editing and account deletion exist | Make help order-specific, reduce mandatory profile fields, explain verification requirements, and verify deletion behaviour end to end. |
| Notifications | In-app inbox and push handling exist | Contextual opt-in is now implemented. Next: group service updates and promotions, add preference controls, and test cold-start deep links after authentication. |
| AI / voice / photo booking | An assistant and vision/voice paths exist | Keep explicit microphone/camera actions, editable interpretation and a clear final confirmation. Apply saved care requests consistently; ensure manual booking always remains available. |
| Offline / performance | Token refresh, local cart and caches exist | Keep order snapshots readable offline; label stale data; avoid silent zero balances and duplicate live connections. Profile cold start and memory on a low-end phone. |

## Innovations worth building next

1. **Book my usual.** Reuse the last successful service/address/preferences, then ask for a fresh slot. Revalidate prices and never auto-submit.
2. **Care passport.** Optional fabric, stain, finishing and allergy-sensitive requests attached to a garment profile. Staff confirm feasibility; requests are not promises. This copy provides the first step with device-saved care requests.
3. **Pickup readiness card.** A short, order-specific checklist: empty pockets, keep delicate items separate, confirm pickup address. Show only near pickup time.
4. **Transparent care timeline.** “Collected → inspected → cleaning → quality check → ready to deliver,” with timestamped proof and a clear correction route if count or condition is wrong.
5. **Family / household profiles.** Separate pickup instructions and garment preferences by household member without repeated address entry.
6. **Optional repeat schedule.** Let customers propose a weekly pickup and confirm upcoming appointments. This requires backend scheduling, cancellation rules and consent; no automation was created here.

Avoid adding new games or a permanent assistant overlay before booking reliability, pricing clarity and tracking are resolved.

## Suggested delivery sequence and measures

**Before release:** Pezvo integration/configuration, real-device booking and cancellation acceptance, pricing/fallback correctness, idempotency, contacts/legal/store setup.

**Next UX iteration:** searchable catalogue, unified progress/estimate language, reliable draft resume, explicit failure states and accessibility on the remaining screens.

**Then:** book-my-usual, garment care profiles, proof-of-care timeline and optional repeat pickups.

Validate with 5–8 representative customers, including a first-time user, a repeat user and someone using large text. Give them tasks without coaching: find the price of a shirt, book without counting, edit the address, track an order, and get help. Record completion, mis-taps, backtracking and confusion. Proposed targets are under one minute for a repeat booking and at least 90% unassisted completion of the core tasks; these are targets, not measured results.

Measure the funnel from service view → pickup selection → address → review → confirmed booking; also track failed submissions, duplicate bookings, support contacts per order, permission denial recovery and repeat booking rate. Do not record OTPs, payment details or free-text care notes in analytics.

## Validation and limits

- Automated tests cover existing pickup-date/pricing-choice/auth-token/attribution regressions, new order filtering, care-note composition and persistence, quick-pickup entry, preview booking, and the redesigned home.
- Home layouts were exercised at 375×812, 812×375 and 768×1024 in light/dark mode with 1×, 2× and 3.2× text scaling and reduced motion.
- Flutter guideline tests check touch target labels/sizes and visible-home text contrast; screenshots are in `docs/screenshots/`.
- The web preview compiles. Android build and final analysis results are recorded in the corresponding `docs/` logs and `VERIFICATION.md`.
- No live booking, OTP, payment, notification, email or message was sent. No backend migration, deployment, store submission or iOS signing was performed.
- TalkBack/VoiceOver, real-device performance, every inherited screen, live pricing, merchant reconciliation, accessibility of invoices and complete offline behaviour still need acceptance testing.

The accessibility targets follow [Flutter's accessibility guidance](https://docs.flutter.dev/ui/accessibility). Package/bundle separation follows [Flutter Android deployment](https://docs.flutter.dev/deployment/android) and [iOS deployment](https://docs.flutter.dev/deployment/ios); the IDs still require platform registration.
