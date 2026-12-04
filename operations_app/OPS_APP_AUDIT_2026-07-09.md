# Pezvo Operations App — End-to-End Audit (2026-07-09)

Read-only audit across ops app, customer app, and backend. Findings verified in code (file:line). No code was changed.

---

## VERDICT
The ops app has **solid server-side business logic** (COD enforcement, accept-race handling, status guards, coin/discount math are all correct), but a handful of **client-side plumbing bugs make critical flows silently fail** and there are **real authorization holes in the backend**. Not safe for real riders/customers until the 🔴 items are fixed. Most 🔴 fixes are small and contained.

---

## 🔴 CRITICAL (fix before onboarding real riders/customers)

### C1. Every 4xx error is shown as SUCCESS  *(found by all 3 app agents)*
`dio_client.dart:37` uses `validateStatus: (s) => s < 500`, so Dio never throws on 400/401/409, and repositories never check the `success` flag.
- **Wrong delivery OTP still shows "Delivery Complete!"** — order stays OutForDelivery, COD may go uncollected. The "payment not collected" sheet is dead code.
- Wrong pickup OTP → still shows "Pickup Complete!"
- Photo upload rejected (401/too-large) → marked "uploaded" and the local file is **deleted → permanent photo-proof loss**
- Offer-accept 409 (expired/lost) → rider **stuck on a frozen offer screen** (back is blocked)
- Same for item submission, collect-payment, facility status updates
- **Fix:** revert `validateStatus` to `< 400` (auth screens already handle DioException correctly) OR add an interceptor that throws when `success == false`. Then verify each screen's error path. **This is the single highest-impact fix.**

### C2. No role authorization on backend `/api/facility/*` and `/api/riders/*`  *(security)*
The route groups only require *"logged in,"* not a role. There is no FacilityStaff policy at all.
- **Any valid token — including a customer's app token — can:** list every order with customer names/addresses/coordinates, view pickup photos, change processing stages, verify drop OTPs, dispatch riders, and **edit customer bills**.
- `/api/riders/me/jobs` auto-creates a rider row for any user and dispatches live orders to them.
- Admin-only rider endpoints (`/{id}/availability`, `/location`, `/jobs`, `/earnings`) have no AdminOnly policy either.
- **Fix:** add `FacilityStaffOnly` / `RiderOnly` / `AdminOnly` policies and apply to each group; stop auto-creating Rider rows for non-Rider roles.

### C3. SignalR realtime is dead app-wide  *(found by 3 agents)*
Dashboards read the JWT from `SharedPreferences`, but we deliberately moved it to secure storage and **delete** the prefs copy → token always null → hub never connects.
- Facility "bag awaiting intake" and rider "new delivery job" pushes never arrive. Facility has **no polling fallback** (only pull-to-refresh); 60-second delivery offers expire before the rider's next poll.
- **Fix:** read the token via `AuthTokenStorage.read()` in both dashboard connect sites (one line each).

### C4. No status-transition enforcement on facility status update
`PATCH /api/facility/orders/{id}/status` allows almost any jump: mark **Ready straight from PickedUp** (skips intake + item verification, fires "laundry ready" to customer), or drag a **live delivery backwards to processing** — customer tracker jumps around. No concurrency check.
- **Fix:** validate against current status (forward-only matrix; reject from OutForDelivery/Delivered/Cancelled), ideally with an expected-current-status or rowversion.

### C5. No token refresh — app silently dies after 24h mid-shift  *(found by 3 agents)*
Backend issues a refresh token; the ops app stores only the access token and never calls `/api/auth/refresh`. On expiry the interceptor clears the token but **doesn't navigate to login** — dashboard shows "Failed to load" forever until the app is force-killed. Also, **opening the app offline logs the rider out permanently** (network error treated as auth failure).
- **Fix:** store refresh token, add refresh-on-401 interceptor + route to /login on failure; only clear session on real 401/403, never on network errors. Call `/api/auth/logout` on logout.

### C6. Push notifications are entirely non-functional
No `google-services.json` / `GoogleService-Info.plist`; Gradle plugin commented out; **zero message handling** (`onMessage`/`onMessageOpenedApp`/background handler all absent); token rotation never synced to backend.
- Riders get **no closed-app job alerts** — offers only appear while the app is foregrounded and polling. Location permission + background modes are declared for a feature that can't run.
- **Fix:** add Firebase config files, re-enable the plugin, register background + tap handlers, PATCH token on rotation. (Backend also needs to send rider FCM on dispatch — see M-notifications.)

### C7. Rider Earnings tab always shows ₹0
Client model (`totalEarnings/jobCount/...`) and backend DTO (`todayEarnings/weekEarnings/...`) share **zero fields** → everything parses to 0. The `period` param the app sends isn't accepted. `Rider.TodayEarnings` is never written.
- **Fix:** align DTO/model, implement the period filter, compute today's earnings.

### C8. Release build is debug-signed + committed production secrets  *(known)*
`build.gradle.kts` release uses the debug keystore → can't ship to Play; distributing a "release" now dead-ends upgrades. `appsettings.json` has the live Neon DB password committed to a public repo.
- **Fix:** proper release keystore + `key.properties`; rotate DB password, move secrets to env vars, gitignore.

---

## 🟡 MEDIUM

- **M1. Env toggle (Render/Local) is live in release builds.** A rider can tap it to "Local," it persists, and the app points at localhost forever ("no internet") with no obvious way back. Wrap in `kDebugMode` and force Render in release.
- **M2. Availability toggle is decorative.** Backend auto-dispatch never checks `IsAvailable`, and the toggle isn't hydrated on launch → "offline" riders still get offers and ring alerts every ~60s. Gate dispatch on availability; hydrate from backend.
- **M3. Logout is incomplete.** Doesn't call backend logout (FCM token stays, refresh token not revoked), doesn't disconnect SignalR, doesn't stop the poll timer (keeps hitting `/me/jobs` from the login screen).
- **M4. No customer push on OutForDelivery / Delivered.** Both transitions emit nothing → tracker sits at "Processing/Ready" while the rider is driving; **no "order delivered" notification ever**. Add `OrderUpdated` + FCM mirroring confirm-pickup.
- **M5. Cancel/reschedule "stand-down" to riders is a dead notification.** Backend sends `OrderUpdated`, but the ops app only subscribes to `ReceiveNotification`/`NewJobAvailable` → the job just vanishes with no message; no rider FCM either.
- **M6. Customer tracker offers Cancel at RiderAssigned, backend rejects it** (only Pending/Confirmed cancellable) → the action always fails, and the dialog promises a rider stand-down that doesn't happen. (order_detail_screen was already fixed; tracker drifted.)
- **M7. Online-paid cancellation never refunds.** Cancel refunds coins/coupon but never calls Razorpay refund or sets PaymentStatus.Refunded. Latent (Razorpay UI disabled) but the webhook path is live.
- **M8. Delivery job offer is SignalR-only, 60s TTL, no FCM** → backgrounded rider misses it, facility must re-dispatch.
- **M9. Backend error messages are systematically lost** (`data as Map` throws TypeError on 400) → staff sees "type 'Null' is not a subtype" instead of "A delivery is already in flight" / "Invalid code."
- **M10. No router auth/role guard** (no GoRouter redirect) — routes are navigable without login/role; only backend auth stops it (weakened by C2).
- **M11. "Call customer" dials a masked number** (`XXXXXX1234`) — feature can't work. Remove it or add a server call-relay.
- **M12. No location tracking exists** despite full backend support → "nearest rider" picker has no real distances; live tracking never gets data.
- **M13. `collect-payment` has no lifecycle guard** — callable on expired/completed assignments and before facility recount; can lock a provisional amount as Captured.
- **M14. `/arrived` has no state guard** — a stale/duplicate call can rewind a PickedUp order back to PickupInProgress and reissue an OTP.
- **M15. No facility scoping** — every facility sees every other facility's orders/stats/riders. Fine with one store, silently wrong at store #2.
- **M16. Reschedule button shown at PickupInProgress**, backend always rejects.
- **M17. `reset-to-ready` recovery endpoint nearly unguarded** (only rejects Delivered) and role-less — can force a never-picked-up order to ReadyForDelivery and cancel active deliveries.
- **M18. Facility "date" filter mixes local date with UTC window** → IST orders received 00:00–05:30 bucket to the wrong day.

---

## 🟢 MINOR
- Shoe-photo proof flow is unreachable dead code → shoe orders silently skip mandatory photos.
- Version shows "v1.0.0" (hardcoded) while pubspec is 1.1.0+2.
- Unused ACCESS_FINE/COARSE_LOCATION permissions declared → Play Console will flag.
- Tracker snackbar labels every `OrderUpdated` as "bill updated" (even cancellations/washing).
- JWTs/OTPs logged via LogInterceptor (inert in release, but gate with kDebugMode).
- Two overlapping 15s poll loops on the rider dashboard (battery/data drain; keeps running backgrounded + after logout).
- UPI QR rendered via third-party `api.qrserver.com` with the full payment URI (privacy/availability dependency).
- Fixed-OTP demo accounts (123456) in prod config — fine for review, should be env-gated/least-privilege.
- SignalR ignores the env toggle (hardcoded base URL); no reconnect after initial connect failure.
- Pickup "earning will be credited" copy — pickups never actually pay (only deliveries do).

---

## ✅ WHAT'S SOLID (verified correct)
- **COD enforcement is genuinely server-side** — delivery can't complete unless payment Captured/Authorized or zero-total; rider can't spoof Razorpay. (Only the *UI display* is wrong via C1.)
- **Accept-race handling** — partial unique index + xmin concurrency + distinct 409 codes; two riders/facilities can't double-book.
- **Status-machine guards** on confirm-pickup/delivery/drop; ownership filter (`RiderId == rider.Id`) prevents acting on foreign assignments (404).
- **OTP hygiene** — SHA-256 hashed, cleared after use, excluded from lock-screen banners; two-sided drop handshake with TTL.
- **Item edit / bill recalc** — server-side from live catalog, express % re-applied, discounts capped (no free-order exploit), excess coins refunded with ledger, broadcast to customer.
- **Coins** — earn-once guard, refunded atomically with coupon/promo on cancel.
- **Offline photo queue** — durable, persisted, serial, connectivity-gated (undermined only by C1).
- **Staff auth** — login-only (no user creation), enumeration-safe, rate-limited, secure storage with legacy migration.
- **Status vocabulary + transitions** consistent across all 3 apps + admin; COD amount identical rider↔customer; timezone uniformly UTC→local (except M18).

---

## SUGGESTED FIX ORDER
**Sprint 1 (blockers, mostly 1-line-ish):** C1 validateStatus → C3 SignalR token → C2 role policies → C4 transition guard → C5 refresh flow.
**Sprint 2:** C6 FCM (config + handlers + rider dispatch push) → C7 earnings → C8 release signing + secret rotation → M1 env toggle → M3 logout.
**Sprint 3:** notification dead-spots (M4/M5/M8), M9 error messages, M13/M14 lifecycle guards, M11 call number.
**Backlog:** M12 location, M15 facility scoping, M18 timezone, remaining 🟢.
