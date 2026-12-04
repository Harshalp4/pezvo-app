# Source audit coverage

21 November 2026. Source inventory of the existing customer app; this is not a claim that each screen has passed device or live-service testing.

| Feature | Screen / sheet | Lines |
|---|---|---:|
| ai_booking | `features/ai_booking/presentation/screens/ai_booking_screen.dart` | 105 |
| auth | `features/auth/presentation/screens/email_auth_screen.dart` | 1234 |
| auth | `features/auth/presentation/screens/onboarding_screen.dart` | 224 |
| auth | `features/auth/presentation/screens/otp_screen.dart` | 430 |
| auth | `features/auth/presentation/screens/phone_auth_screen.dart` | 572 |
| auth | `features/auth/presentation/screens/profile_setup_screen.dart` | 482 |
| auth | `features/auth/presentation/screens/splash_screen.dart` | 200 |
| home | `features/home/presentation/screens/guest_catalog_screen.dart` | 288 |
| home | `features/home/presentation/screens/home_screen.dart` | 644 |
| orders | `features/orders/presentation/screens/add_items_screen.dart` | 415 |
| orders | `features/orders/presentation/screens/address_screen.dart` | 651 |
| orders | `features/orders/presentation/screens/cart_screen.dart` | 526 |
| orders | `features/orders/presentation/screens/garment_count_screen.dart` | 1525 |
| orders | `features/orders/presentation/screens/item_type_selection_screen.dart` | 205 |
| orders | `features/orders/presentation/screens/order_confirmed_screen.dart` | 741 |
| orders | `features/orders/presentation/screens/order_detail_screen.dart` | 1405 |
| orders | `features/orders/presentation/screens/order_history_screen.dart` | 920 |
| orders | `features/orders/presentation/screens/order_summary_screen.dart` | 1711 |
| orders | `features/orders/presentation/screens/order_tracker_screen.dart` | 1206 |
| orders | `features/orders/presentation/screens/photo_viewer_screen.dart` | 246 |
| orders | `features/orders/presentation/screens/pickup_slot_screen.dart` | 850 |
| orders | `features/orders/presentation/screens/reschedule_pickup_sheet.dart` | 393 |
| orders | `features/orders/presentation/screens/service_selection_screen.dart` | 886 |
| orders | `features/orders/presentation/screens/treatment_selection_screen.dart` | 373 |
| orders | `features/orders/presentation/screens/treatment_summary_screen.dart` | 293 |
| orders | `features/orders/presentation/screens/upi_qr_sheet.dart` | 212 |
| profile | `features/profile/presentation/screens/about_screen.dart` | 194 |
| profile | `features/profile/presentation/screens/add_address_screen.dart` | 794 |
| profile | `features/profile/presentation/screens/edit_profile_screen.dart` | 409 |
| profile | `features/profile/presentation/screens/help_support_screen.dart` | 328 |
| profile | `features/profile/presentation/screens/notifications_screen.dart` | 310 |
| profile | `features/profile/presentation/screens/profile_screen.dart` | 770 |
| profile | `features/profile/presentation/screens/refer_earn_screen.dart` | 348 |
| profile | `features/profile/presentation/screens/saved_addresses_screen.dart` | 443 |
| profile | `features/profile/presentation/screens/student_verify_screen.dart` | 421 |
| referral | `features/referral/presentation/screens/refer_screen.dart` | 507 |
| rewards | `features/rewards/presentation/screens/bubble_pop_screen.dart` | 607 |
| rewards | `features/rewards/presentation/screens/order_milestones_screen.dart` | 326 |
| rewards | `features/rewards/presentation/screens/rewards_hub_screen.dart` | 214 |
| rewards | `features/rewards/presentation/screens/sock_match_screen.dart` | 405 |
| rewards | `features/rewards/presentation/screens/win_celebration_screen.dart` | 275 |
| savings | `features/savings/presentation/screens/savings_screen.dart` | 363 |

## Shared layers included

Router, navigation shell, light/dark themes, auth/session handling, network client/interceptor, API configuration, FCM setup, order draft and order-list state, catalogue repository, home repository, local preferences, native app identity, signing references, icon and logo assets, and the existing test suite.

## Static indicators

- 42 screen/sheet files in the customer app.
- 159 Dart files in the source customer app (including Firebase options).
- 172 explicit 8–11 point font declarations. This is a risk indicator, not proof that every declaration is an accessibility failure.
- Operations app, admin app and backend were not forked. Backend order status and payment endpoints were inspected only to check integration assumptions.
