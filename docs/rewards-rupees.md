# Rewards in rupees (Pezvo Cash): API contract

Every reward is now **Pezvo Cash**: the existing rupee wallet (`/api/wallet`). Coins are no longer
earned or spent. Tiers (Gold / Platinum / Diamond) are gone. Every amount, limit and switch below is
set in **admin → Settings → Rewards (₹)** and stored in `AppConfig`; a key that was never saved falls
back to the default shown here (server and public config both).

All responses keep the usual envelope `{ "success": true, "message": null, "data": … }`. JSON is
camelCase. Amounts in rupees are numbers (decimals serialise as e.g. `100.0` or `100`); reward amounts
are always whole rupees.

Server version: commits `e57fe19` (API) and `24835c4` (admin) on `main`, migration
`20261225070833_RewardsInRupees`.

---

## 1. Settings (AppConfig keys)

| Key | Default | Public (`GET /api/config`) | Meaning |
|---|---|---|---|
| `cashback_percent` | `1` | yes | Cashback, % of what the customer **paid** (`totalAmount`, after every discount and Pezvo Cash) on a delivered, non-test order. Rounded **down** to whole ₹; nothing if under ₹1. `0` = off. Care level multiplier applies (2 = double). |
| `wallet_max_rupees_per_order` | `75` | yes | Most Pezvo Cash one order can use, ₹. `0` = no ₹ limit. |
| `wallet_max_percent_per_order` | `0` | yes | Optional extra limit, % of items total. `0` = no % limit. The migration set it to `0` in production (flat ₹75). |
| `wallet_coupon_exclusive` | `true` | yes | Coupon/promo/student discount OR Pezvo Cash on one order. |
| `welcome_wallet_amount` | `300` | yes | Welcome money at sign-up, ₹. |
| `welcome_wallet_expiry_days` | `90` | yes | Welcome money expires after N days (`0` = never). |
| `referral_reward_rupees` | `100` | yes | ₹ for the person who shared the code. |
| `referral_friend_reward_rupees` | `0` | yes | ₹ for the friend (they already get welcome money). |
| `referral_min_order_rupees` | `299` | yes | Friend's order must be at least this, **after coupons/discounts, before Pezvo Cash** (`totalAmount + walletDiscount`). |
| `referral_credit_on` | `delivered` | yes | `delivered` or `placed`: when a qualifying order releases the reward. |
| `referral_requires_review` | `true` | no | Admin checks the friend before the reward is credited. |
| `referral_reminder_days` | `7` | no | Remind the referrer when the friend has not ordered after N days. `0` = off. |
| `golden_hour_enabled` | `true` | yes | One pickup slot a day earns a bonus. |
| `golden_hour_rupees` | `10` | yes | Golden hour bonus, ₹, credited on delivery. `0` = off. |
| `streak_rewards_rupees` | `[1,1,2,2,3,5,10]` | yes | Daily check-in ₹ for day 1..N (JSON array of whole numbers). After the last day the last amount repeats. Missing a day restarts at day 1. |
| `games_enabled` | `true` | yes | Games on/off. |
| `game_max_rupees_per_play` | `2` | yes | Most one play can win, ₹ (a perfect score). |
| `game_max_rupees_per_day` | `5` | yes | Most games can win per customer per day, across all games. |
| `game_max_plays_per_day` | `3` | yes | Plays per game per day. |
| `scratch_prizes` | see below | no | Delivery scratch card prize table. |
| `coin_conversion_rate` | `10` | no | Coins per ₹1 for the one-off conversion (falls back to `coins_per_rupee`). |
| `coin_conversion_message` | `Your {coins} coins are now ₹{rupees} in Pezvo Cash. Use it on your next order.` | no | Notification text after conversion. |
| `refer_title`, `refer_subtitle`, `refer_share_text` | `Refer & Earn ₹100`, `Get ₹100 Pezvo Cash when your friend's first order of ₹299+ is delivered`, share text with `{code}` | yes | Refer & earn texts (now editable in Settings → Rewards (₹)). The migration replaced the old "₹50 each in coins" texts only where they were never edited. |

**Website (pezvo.in)** reads these from `GET /api/config`: `cashback_percent`,
`referral_reward_rupees`, `referral_min_order_rupees`, `wallet_max_rupees_per_order`,
`wallet_max_percent_per_order`, `welcome_wallet_amount`. They are always present in the response
(defaults filled in when never saved).

`scratch_prizes` default:

```json
[{"type":"WalletCredit","value":10,"weight":30},{"type":"WalletCredit","value":20,"weight":20},
 {"type":"WalletCredit","value":50,"weight":8},{"type":"WalletCredit","value":5,"weight":20},
 {"type":"PercentDiscount","value":10,"weight":12},{"type":"BetterLuck","value":0,"weight":10}]
```

Allowed types: `WalletCredit` (₹ to Pezvo Cash), `FlatDiscount` (₹ off coupon), `PercentDiscount`
(% off coupon), `FreeDelivery`, `BetterLuck`. `BonusCoins` is never dealt any more.

### Public config: legacy keys

Still returned so old app versions don't break, but forced values:
`coin_earn_percent = "0"`, `coins_earned_percent = "0"`, `max_coin_redemption_percent = "0"`.
`coins_per_rupee`, `coin_value_rupees`, `referral_bonus_coins`, `loyalty_gold_threshold`,
`loyalty_platinum_threshold`, `loyalty_diamond_threshold` are still returned but **must be ignored**
by new app builds (no coins, no tiers).

---

## 2. Customer app endpoints

### Wallet (Pezvo Cash): `GET /api/wallet`

Unchanged shape. New transaction `type` values (string): `Cashback`, `GoldenHour`, `Streak`, `Game`
(plus existing `ScratchWin`, `Referral`, `CoinsConverted`, `OrderPayment`, `OrderPaymentReversal`,
`AdminAdjustment`, `GiftCard`, `WelcomeBonus`, `WelcomeExpired`, `Refund`).

```json
{ "balance": 113, "transactions": [ { "id": "…", "amount": 3, "type": "Cashback",
  "description": "1% cashback · PZ-1234", "orderId": "…", "orderNumber": "PZ-1234", "createdAt": "…" } ],
  "welcomeRemaining": 225, "welcomeExpiresAt": "…", "maxPercentPerOrder": 0, "maxRupeesPerOrder": 75 }
```

`POST /api/wallet/convert-coins` `{ "coins": 155 }` still works for old apps while a customer has
coins: whole rupees only at `coin_conversion_rate` (155 coins → ₹15, 5 coins stay). After the admin
conversion everyone has 0 coins, so it answers `"You don't have that many coins."`. New apps should
not show it.

### Orders

`POST /api/orders` and `POST /api/orders/preview`: `coinsToRedeem` is **ignored** (treated as 0).
Send `useWallet: true` to pay with Pezvo Cash (capped as configured).

`OrderPreviewDto` new fields:

| Field | Meaning |
|---|---|
| `goldenHourRupees` | Golden hour bonus this booking earns on delivery (0 if not golden). |
| `cashbackToEarn` | Cashback this bill earns on delivery (whole ₹, 0 for test orders). |
| `cashbackPercent` | Current cashback %. |

Legacy, always 0 now: `coinDiscount`, `coinsRedeemed`, `goldenHourCoins`, `coinsToEarn`.

`OrderDetailDto` (`GET /api/orders/{id}`) new fields: `goldenHourRupees`, `cashbackAmount` (credited
on delivery; 0 before). Existing `walletDiscount` = "Pezvo Cash used". Legacy: `coinsEarned`,
`coinsRedeemed`, `coinDiscount` (non-zero only on old orders; show "Coins used" only when > 0),
`goldenHourCoins` (old orders only), `coinsRequested` (always 0).

`OrderDto` (list): `coinDiscount` legacy (old orders only), `walletDiscount` = Pezvo Cash used.

`GET /api/slots?date=…` → `SlotDto` new field `goldenHourRupees` on the golden slot;
`goldenHourCoins` is always 0.

### Rewards

`GET /api/rewards/streak` → `StreakDto`:

```json
{ "currentStreak": 3, "longestStreak": 5, "totalCoinsEarned": 40, "checkedInToday": false,
  "todayReward": 2, "lastCheckIn": "…", "todayRewardRupees": 2, "totalRupeesEarned": 4,
  "rewardsRupees": [1,1,2,2,3,5,10] }
```

`todayReward` now means rupees (same as `todayRewardRupees`). `totalCoinsEarned` is the old coin total.

`POST /api/rewards/streak/check-in` → `{ "coinsEarned": 0, "newStreak": 3, "totalCoinsEarned": 40,
"message": "Day 3! ₹2 added to your Pezvo Cash.", "rupeesEarned": 2, "totalRupeesEarned": 4 }`.

`GET /api/rewards/games/{bubble_pop|sock_match}/status` → adds `gamesEnabled`, `rupeesEarnedToday`,
`rupeesLeftToday`, `maxRupeesPerPlay`, `maxRupeesPerDay`; `maxPlaysPerDay` comes from settings;
`canPlay` is false when games are off. `coinsEarnedToday` is always 0.

`POST /api/rewards/games/{type}/play` `{ "score": 40 }` → adds `rupeesAwarded`, `newWalletBalance`,
`rupeesEarnedToday`, `rupeesLeftToday`. `coinsAwarded` is 0; `newCoinBalance` is the leftover coin
balance. When games are off: `success:false`, message "Games are taking a break. Check back soon!".
Scoring (server side): Bubble Pop score/3 points out of 15, Sock Match score/10 out of 10 (score
0–100); ₹ = floor(perPlayCap × points / best), then limited by what's left today.

Scratch cards (`/api/rewards/scratch-cards`, `…/{id}/reveal`): unchanged shapes. Old unscratched
`BonusCoins` cards are revealed as `WalletCredit` with value = coins / `coin_conversion_rate`
rounded down (or `BetterLuck` if that is ₹0); the list then shows `"WalletCredit"`. In
`ScratchRevealDto` / `SpinResultDto`, `rewardType` is the enum **number** (as before):
0 PercentDiscount, 1 FlatDiscount, 2 FreeDelivery, 3 BonusCoins (legacy), 4 BetterLuck, 5 WalletCredit.
The spin wheel never had coin prizes and is unchanged.

`GET /api/rewards/summary` → `coinBalance` legacy (0 after conversion); show `walletBalance`.

### Refer & earn

New: **`GET /api/referrals/friends`**

```json
{
  "referralCode": "AB12CD34",
  "rewardRupees": 100, "friendRewardRupees": 0, "minOrderRupees": 299, "creditOn": "delivered",
  "totalEarnedRupees": 100, "onHoldRupees": 200,
  "friends": [
    { "id": "…", "friendName": "Riya", "joinedAt": "…", "status": "joined_no_order",
      "statusText": "No order placed yet by your friend.", "rewardRupees": 100,
      "orderAmount": null, "creditedAt": null, "rejectionReason": null }
  ]
}
```

Friend `status` values:

| status | When | `orderAmount` |
|---|---|---|
| `joined_no_order` | Signed up with the code, no counted order yet (or only a rider-count order with no bill yet). Reward on hold. | null |
| `ordered_below_min` | Has orders but the biggest bill is under the minimum. | biggest bill |
| `order_in_progress` | A qualifying order exists and is waiting for delivery (credit on delivered). | that bill |
| `waiting_check` | Qualifying order done; admin is checking. | null |
| `credited` | ₹ added to Pezvo Cash (`creditedAt`). | null |
| `rejected` | Not rewarded (`rejectionReason`, or "Expired"). | null |

`onHoldRupees` = rewards of friends not yet credited or rejected. `rewardRupees` per friend is fixed
when the friend joined.

`GET /api/referrals/my-code` → `ReferralStatsDto` adds `totalEarnedRupees`, `onHoldRupees`,
`rewardRupees`, `friendRewardRupees`, `minOrderRupees`, `creditOn`. `totalCoinsEarned` is legacy.

`GET /api/referrals/history` → each item adds `rewardStatus` (same values as above),
`rewardRupees`, `orderAmount`, `creditedAt`. `status` (enum name) and `coinsEarned` kept for old apps.

`POST /api/referrals/apply` unchanged (fraud checks unchanged: own code, already applied, already
ordered, circular).

**Flow**

1. Friend applies the code → referral `Pending` with `rewardRupees` = `referral_reward_rupees`
   (on hold). Referrer notified.
2. Each order event of the friend (placed, rider count finalised, delivered, cancelled) re-checks:
   test and cancelled orders never count; bill `totalAmount + walletDiscount` must be ≥ minimum.
3. `credit_on = delivered`: a qualifying order that is placed sends the referrer one notification
   ("comes to your Pezvo Cash after it is delivered"); on delivery the reward is released.
   `credit_on = placed`: released when the qualifying order is placed (or counted).
4. Released + `referral_requires_review = true` → `AwaitingCheck` (admin Customers → Referrals to
   check). If that order is cancelled before the check, the referral goes back on hold.
   Released + review off, or admin approves → `Completed`, ₹ credited to the referrer
   (`WalletTxnType.Referral`), and to the friend if `friendRewardRupees > 0`.
5. Admin rejects → `Rejected` with a reason; referrer notified (friend only if they had a reward).
6. Reminder: once per referral, when the friend has no order `referral_reminder_days` after joining
   (worker every 3 h, 10:00–20:00 IST).

A credited reward is not taken back if the order is later cancelled (relevant only with
`credit_on = placed`).

### Notifications (all `type: "Referral"` unless noted)

| Title | When |
|---|---|
| Your friend joined Pezvo | Friend applied the code: "₹100 is on hold for you…" |
| Your friend placed an order | Qualifying order placed, credit on delivery |
| Referral reward added | Reward credited |
| Referral bonus added | Friend's own reward credited (only if `friendRewardRupees > 0`) |
| About your referral reward | Admin rejected (to the referrer) |
| About your referral bonus | Admin rejected (to the friend, only if they had a reward) |
| ₹100 is waiting for you | Reminder, friend hasn't ordered |
| Your coins are now Pezvo Cash (`type: "Coins"`) | Admin coin conversion |

Cashback, golden hour, streak and game credits send no push (they show in the wallet history).

---

## 3. Ops app

Rider/ops job DTOs add `goldenHourRupees` next to the legacy `goldenHourCoins` (0 for new orders).
Facility order JSON adds `goldenHourRupees`. Delivery no longer writes coins; cashback, golden hour
and referral are credited server-side on delivery.

---

## 4. Admin API (for reference)

- `GET /api/admin/rewards/convert-coins/preview?skipTestCustomers=true` (settings.manage) →
  `{ customers, totalCoins, totalRupees, rate, skipTestCustomers, testCustomersSkipped, messageTemplate, lastRun }`
- `POST /api/admin/rewards/convert-coins` `{ "skipTestCustomers": true }` (permission
  `rewards.convert_coins`; the Admin role's `*` includes it) →
  `{ converted, totalCoins, totalRupees, rate, testCustomersSkipped, failed }`.
  Per customer, in one transaction: coin ledger debit, wallet credit `CoinsConverted`
  (floor(coins / rate)), `CoinBalance = 0`; notification when ₹ > 0. Coins worth under ₹1 are cleared
  with no credit. Re-running converts only coins still left. **Never runs automatically.**
- `GET /api/admin/customers/{id}/wallet` → same shape as `GET /api/wallet`.
- `CustomerListDto` adds `walletBalance`. `AdminReferralCheckDto` adds `rewardRupees`,
  `friendRewardRupees`, `orderAmount`, `orderStatus`, `creditedAt`. Referral insights add
  `rupeesToReferrers`, `rupeesToFriends`, `rupeesOnHold`, `pending`; top referrers add `rupeesEarned`.
  P&L adds `totalWalletDiscount`, `totalCashbackCredited`, `totalRewardsCredited`, `rewardsBySource`.

---

## 5. Migration notes (`RewardsInRupees`)

- New columns: `Orders.CashbackAmount`, `Orders.GoldenHourRupees`, `GamePlays.RupeesAwarded`,
  `UserStreaks.TotalRupeesEarned`, `Referrals.RewardRupees`, `FriendRewardRupees`, `CreditedAt`,
  `QualifyingNotifiedAt`, `ReminderSentAt`. Old coin columns are kept for history.
- New reward keys are inserted by `Key` with `ON CONFLICT DO NOTHING`, so values an admin already
  saved are kept; `wallet_max_percent_per_order` is set to `0` (flat ₹75 per order).
- Referrals: `Pending` and `AwaitingCheck` get `RewardRupees` = `referral_reward_rupees` (100),
  friend 0; they keep their status and follow the new rules (an `AwaitingCheck` one is credited on
  approval). Already paid coin referrals show `RewardRupees = coins / 10` for history.
- Orders booked before the deploy with golden hour coins pay floor(coins / rate) ₹ on delivery.
- Coins are **not** converted by the migration: an admin runs "Convert all coins to Pezvo Cash" in
  Settings → Rewards (₹).

## 6. What the customer app should do

- Read public config keys from section 1; show Pezvo Cash only (no coins, no tiers).
- Checkout: stop sending `coinsToRedeem`; show `walletDiscount` as "Pezvo Cash used", limit text
  from `wallet_max_rupees_per_order` / `wallet_max_percent_per_order`; show `cashbackToEarn` and
  `goldenHourRupees` from the preview.
- Refer & earn screen: `GET /api/referrals/friends` (statuses above), copy from `refer_*` keys,
  amounts from `referral_reward_rupees` / `referral_min_order_rupees` / `referral_credit_on`.
- Streak, games, scratch: use the rupee fields; hide games when `games_enabled` is false.
- Home rewards ribbon: the admin default text is now "Games, Pezvo Cash and your free {free_order}
  order"; replace any built-in "coins" fallback in the app.
