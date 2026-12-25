namespace Pezvo.API.Infrastructure.Data.Configurations;

using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
using Pezvo.API.Domain.Entities;

public class AppConfigConfiguration : IEntityTypeConfiguration<AppConfig>
{
    public void Configure(EntityTypeBuilder<AppConfig> builder)
    {
        builder.HasKey(c => c.Id);
        builder.Property(c => c.Key).HasMaxLength(100).IsRequired();
        builder.HasIndex(c => c.Key).IsUnique();
        builder.Property(c => c.Value).HasMaxLength(4000).IsRequired();
        builder.Property(c => c.Description).HasMaxLength(500);
        builder.Property(c => c.ValueType).HasMaxLength(20).HasDefaultValue("string");
        builder.Property(c => c.IsActive).HasDefaultValue(true);

        var ts = new DateTime(2026, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        builder.HasData(
            Cfg("coin_value_rupees", "0.1", "decimal", "Legacy (coins retired): rupees per coin", ts),
            Cfg("student_discount_percent", "20", "int", "Student discount percentage", ts),
            Cfg("express_charge", "30", "decimal", "Express delivery flat fee ₹", ts),
            Cfg("delivery_hours_standard", "48", "int", "Standard delivery hours", ts),
            Cfg("delivery_hours_specialty", "72", "int", "Specialty (shoes/bags) delivery hours", ts),
            Cfg("delivery_hours_express", "24", "int", "Express delivery hours", ts),
            Cfg("referral_bonus_coins", "500", "int", "Legacy (coins retired): see referral_reward_rupees", ts),
            Cfg("referral_requires_review", "true", "bool", "Check the friend's mobile number in admin before paying the referral reward", ts),
            Cfg("coins_earned_percent", "5", "int", "Legacy (coins retired): see cashback_percent", ts),
            Cfg("min_order_items", "3", "int", "Minimum garments per order", ts),
            Cfg("loyalty_gold_threshold", "500", "int", "Legacy (tiers removed)", ts),
            Cfg("loyalty_platinum_threshold", "1500", "int", "Legacy (tiers removed)", ts),
            Cfg("loyalty_diamond_threshold", "3000", "int", "Legacy (tiers removed)", ts),
            Cfg("service_areas", "[\"Mahape\",\"Vashi\",\"Nerul\",\"Belapur\",\"Kharghar\",\"Panvel\"]", "json", "Active service areas", ts),
            Cfg("ai_tip_morning", "Start your day fresh! Schedule a pickup for your laundry and enjoy clean clothes by evening.", "string", "Morning AI tip", ts),
            Cfg("ai_tip_afternoon", "Don't let laundry pile up. Quick tip: Sort darks and lights before pickup for best results.", "string", "Afternoon AI tip", ts),
            Cfg("ai_tip_evening", "Tomorrow is a new day! Get your clothes ready for pickup and wake up to fresh outfits.", "string", "Evening AI tip", ts),
            Cfg("ai_tip_night", "Pro tip: Check your wardrobe tonight. Schedule a Pezvo pickup for items that need cleaning.", "string", "Night AI tip", ts),

            // ── Trust Strip ──
            Cfg("trust_strip", "[{\"icon\":\"flash_on\",\"label\":\"24h Delivery\",\"color\":\"#FF6B35\"},{\"icon\":\"eco\",\"label\":\"Eco-Friendly\",\"color\":\"#10B981\"},{\"icon\":\"verified_user\",\"label\":\"Free Re-wash\",\"color\":\"#3B82F6\"},{\"icon\":\"star\",\"label\":\"4.8 Rated\",\"color\":\"#F59E0B\"}]", "json", "Trust strip badges on home screen", ts),

            // ── How It Works ──
            Cfg("how_it_works", "[{\"step\":\"STEP 1\",\"emoji\":\"\uD83D\uDCF1\",\"label\":\"Schedule\"},{\"step\":\"STEP 2\",\"emoji\":\"\uD83E\uDDFA\",\"label\":\"We Clean\"},{\"step\":\"STEP 3\",\"emoji\":\"\uD83D\uDE9A\",\"label\":\"Delivered!\"}]", "json", "How it works steps on home screen", ts),

            // ── Refer Config ──
            Cfg("refer_title", "Refer & Earn \u20B9100", "string", "Referral banner title", ts),
            Cfg("refer_subtitle", "Get \u20B9100 Pezvo Cash when your friend's first order of \u20B9299+ is delivered", "string", "Referral banner subtitle", ts),
            Cfg("refer_share_text", "Hey! I use Pezvo for laundry \u2014 it's amazing! \uD83D\uDC55\u2728\n\nGet fresh laundry delivered to your door.\nSign up with my code and get welcome money for your first order.\n\nCode: {code}", "string", "Referral share message ({code} replaced at runtime)", ts),

            // ── Spin Wheel Segments ──
            Cfg("spin_segments", "[{\"label\":\"10% OFF\",\"color\":\"#10B981\",\"type\":\"PercentDiscount\",\"value\":10,\"weight\":10},{\"label\":\"Try Again\",\"color\":\"#6B7280\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":24},{\"label\":\"15% OFF\",\"color\":\"#8B5CF6\",\"type\":\"PercentDiscount\",\"value\":15,\"weight\":8},{\"label\":\"5% OFF\",\"color\":\"#EF4444\",\"type\":\"PercentDiscount\",\"value\":5,\"weight\":7},{\"label\":\"Try Again\",\"color\":\"#9CA3AF\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":24},{\"label\":\"25% OFF\",\"color\":\"#F59E0B\",\"type\":\"PercentDiscount\",\"value\":25,\"weight\":4},{\"label\":\"20% OFF\",\"color\":\"#3B82F6\",\"type\":\"PercentDiscount\",\"value\":20,\"weight\":5},{\"label\":\"Try Again\",\"color\":\"#6B7280\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":18}]", "json", "Spin wheel segment config (label, color, type, value, weight)", ts),

            // ── Streak Rewards ──
            Cfg("streak_rewards", "[5,5,10,10,15,20,50]", "json", "Legacy (coins retired): see streak_rewards_rupees", ts),

            // ── Order Milestones ──
            Cfg("order_milestones", "[{\"count\":1,\"name\":\"Welcome\",\"reward\":\"5% OFF\"},{\"count\":3,\"name\":\"Regular\",\"reward\":\"10% OFF\"},{\"count\":5,\"name\":\"Loyal\",\"reward\":\"15% OFF\"},{\"count\":10,\"name\":\"Super Fan\",\"reward\":\"20% OFF\"},{\"count\":25,\"name\":\"Platinum\",\"reward\":\"Free Pickup\"},{\"count\":50,\"name\":\"Legend\",\"reward\":\"25% OFF\"}]", "json", "Order milestone config", ts),

            // ── Testimonials ──
            Cfg("testimonials", "[{\"name\":\"Sneha Patil\",\"location\":\"Vashi, Navi Mumbai\",\"text\":\"Switched from my local dhobi to Pezvo 3 months ago. The quality is night and day. My husband's formal shirts look brand new every time!\",\"rating\":5,\"color\":\"#1B4D3E\"},{\"name\":\"Rahul Sharma\",\"location\":\"Kharghar, Navi Mumbai\",\"text\":\"Amazing 24h delivery! I book in the morning and get my clothes back next day. Perfect for my work shirts. Highly recommend!\",\"rating\":5,\"color\":\"#8B5CF6\"},{\"name\":\"Priya Desai\",\"location\":\"Panvel, Navi Mumbai\",\"text\":\"My silk sarees came back looking brand new. The dry cleaning quality is premium and prices are very reasonable. Love the coin rewards too!\",\"rating\":5,\"color\":\"#FF6B35\"}]", "json", "Customer testimonials on home screen", ts),

            // ── Flash Deals ──
            Cfg("flash_deals", "[{\"title\":\"30% off dry clean\",\"code\":\"FLASH30\",\"discount\":\"30%\",\"duration_hours\":2,\"is_active\":true},{\"title\":\"20% off wash + iron\",\"code\":\"WASH20\",\"discount\":\"20%\",\"duration_hours\":3,\"is_active\":false}]", "json", "Flash deal offers on home screen", ts),

            // ── Before/After Showcase ──
            Cfg("before_after_showcase", "[{\"title\":\"Formal Shirt \\u2014 Deep Stain Removal\",\"subtitle\":\"Premium wash + steam press\",\"before_image\":\"https://pressoimages.blob.core.windows.net/presso/Gemini_Generated_Image_3f1bri3f1bri3f1b__1_-removebg-preview.png\",\"after_image\":\"https://pressoimages.blob.core.windows.net/presso/Gemini_Generated_Image_3f1bri3f1bri3f1b (2).png\"}]", "json", "Before/After quality showcase images (upload URLs via admin)", ts),

            // ── Announcement ──
            Cfg("announcement_text", "", "string", "Global announcement text (empty = hidden)", ts),
            Cfg("announcement_type", "info", "string", "Announcement type: info / warning / success", ts),

            // ── Contact Info ──
            Cfg("contact_phone", "+919876543210", "string", "Support phone number", ts),
            Cfg("contact_email", "support@pezvo.com", "string", "Support email", ts),
            Cfg("contact_address", "Navi Mumbai, Maharashtra", "string", "Business address", ts),

            // ── Operating Hours ──
            Cfg("operating_start", "08:00", "string", "Operating hours start (HH:mm)", ts),
            Cfg("operating_end", "21:00", "string", "Operating hours end (HH:mm)", ts),

            // ── App Version ──
            Cfg("min_app_version", "1.0.0", "string", "Minimum app version (force update below this)", ts),
            Cfg("latest_app_version", "1.0.0", "string", "Latest app version available", ts),
            Cfg("force_update", "false", "bool", "Force users to update the app", ts),

            // ── AI cost / abuse guard (tune from admin; no redeploy) ──
            Cfg("ai_rate_enabled", "true", "bool", "Enforce AI rate limits + global daily cap", ts),
            Cfg("ai_max_input_chars", "300", "int", "Max characters allowed in an AI booking message", ts),
            Cfg("ai_rate_per_min", "15", "int", "Max AI messages per user per minute", ts),
            Cfg("ai_rate_per_hour", "60", "int", "Max AI messages per user per hour", ts),
            Cfg("ai_rate_per_day", "150", "int", "Max AI messages per user per day", ts),
            Cfg("ai_global_daily_cap", "5000", "int", "Max AI messages across ALL users per day (wallet cap)", ts),
            Cfg("ai_allowlist_emails", "harshal.rpatil5@gmail.com", "string", "Comma-separated emails exempt from AI rate limits + cap", ts),

            // ── Order abuse guard (cap active orders + throttle cancellers) ──
            Cfg("order_guard_enabled", "true", "bool", "Enforce order abuse guards (active-order cap + cancellation throttle)", ts),
            Cfg("order_max_active_per_user", "5", "int", "Max orders a customer can have in progress at once", ts),
            Cfg("order_cancel_window_days", "30", "int", "Look-back window (days) for counting recent cancellations", ts),
            Cfg("order_cancel_threshold", "5", "int", "Cancellations within the window that pause new bookings", ts),
            Cfg("order_guard_allowlist_emails", "harshal.rpatil5@gmail.com", "string", "Comma-separated emails exempt from order abuse guards", ts),

            // ── Customer win-back nudges (OFF by default) ──
            Cfg("customer_nudge_enabled", "false", "bool", "Master switch for automatic win-back nudges to inactive customers", ts),
            Cfg("customer_nudge_inactive_days", "21", "int", "Nudge customers whose last order is older than this many days", ts),
            Cfg("customer_nudge_cooldown_days", "14", "int", "Minimum days between win-back nudges to the same customer", ts),
            Cfg("customer_nudge_max_per_tick", "50", "int", "Max customers nudged per cycle (safety cap)", ts),
            Cfg("customer_nudge_send_hour_start", "10", "int", "Earliest local hour (24h) to send nudges", ts),
            Cfg("customer_nudge_send_hour_end", "20", "int", "Latest local hour (24h, exclusive) to send nudges", ts),
            Cfg("customer_nudge_tz_offset_min", "330", "int", "Local timezone offset in minutes (IST = 330)", ts),
            Cfg("customer_nudge_title", "We miss you at Pezvo 👕", "string", "Win-back notification title", ts),
            Cfg("golden_hour_enabled", "true", "bool", "Mark one pickup slot per day as Golden Hour (bonus Pezvo Cash)", ts),
            Cfg("golden_hour_coins", "20", "int", "Legacy (coins retired): see golden_hour_rupees", ts),

            // ── Customer app extras (public; edited in admin Settings) ──
            Cfg("savings_jar_enabled", "true", "bool", "Show the savings jar on the customer app", ts),
            Cfg("festive_banner_enabled", "false", "bool", "Show the festive wardrobe-care banner on the customer app", ts),
            Cfg("festive_banner_title", "Festive wardrobe care", "string", "Festive banner title", ts),
            Cfg("festive_banner_subtitle", "Silks, sherwanis and lehengas cleaned with extra care", "string", "Festive banner subtitle", ts),
            Cfg("festive_banner_code", "", "string", "Optional promo code the festive banner applies", ts),
            Cfg("festive_banner_starts", "", "string", "Festive banner start date (yyyy-MM-dd, optional)", ts),
            Cfg("festive_banner_ends", "", "string", "Festive banner end date (yyyy-MM-dd, optional)", ts),
            Cfg("care_promise_enabled", "true", "bool", "Show the care promise card on the customer app", ts),
            Cfg("care_promise_title", "Pezvo care promise", "string", "Care promise title", ts),
            Cfg("care_promise_text", "Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.", "string", "Care promise text", ts),
            Cfg("gift_cards_enabled", "false", "bool", "Allow customers to redeem gift cards into their wallet", ts),
            Cfg("wallet_coupon_exclusive", "true", "bool", "Coupon OR wallet on one order: an order with a coupon/promo does not use the wallet", ts),
            // ── Rewards in rupees (Pezvo Cash) — admin Settings → Rewards (₹) ──
            Cfg("cashback_percent", "1", "decimal", "Cashback in Pezvo Cash, % of what the customer paid on a delivered order (0 = off)", ts),
            Cfg("wallet_max_rupees_per_order", "75", "decimal", "Most Pezvo Cash one order can use, ₹ (0 = no ₹ limit)", ts),
            Cfg("wallet_max_percent_per_order", "0", "decimal", "Most Pezvo Cash one order can use, % of items (0 = no % limit)", ts),
            Cfg("welcome_wallet_amount", "300", "decimal", "Welcome money for new customers, ₹ (0 = off)", ts),
            Cfg("welcome_wallet_expiry_days", "90", "int", "Welcome money expires after N days (0 = never)", ts),
            Cfg("referral_reward_rupees", "100", "decimal", "Refer & earn: ₹ for the person who shared the code", ts),
            Cfg("referral_friend_reward_rupees", "0", "decimal", "Refer & earn: ₹ for the friend who joined (0 = none; they get welcome money)", ts),
            Cfg("referral_min_order_rupees", "299", "decimal", "Refer & earn: friend's order must be at least ₹ (after discounts, before Pezvo Cash)", ts),
            Cfg("referral_credit_on", "delivered", "string", "Refer & earn: release the reward when the qualifying order is delivered or placed", ts),
            Cfg("referral_reminder_days", "7", "int", "Remind the referrer when the friend hasn't ordered after N days (0 = off)", ts),
            Cfg("golden_hour_rupees", "10", "int", "Golden hour bonus in Pezvo Cash, ₹ (0 = off)", ts),
            Cfg("streak_rewards_rupees", "[1,1,2,2,3,5,10]", "json", "Daily check-in Pezvo Cash, ₹ per day (day 1..N, last repeats)", ts),
            Cfg("games_enabled", "true", "bool", "Games on/off", ts),
            Cfg("game_max_rupees_per_play", "2", "int", "Most Pezvo Cash one game play can win, ₹", ts),
            Cfg("game_max_rupees_per_day", "5", "int", "Most Pezvo Cash games can win per customer per day, ₹ (all games)", ts),
            Cfg("game_max_plays_per_day", "3", "int", "Plays per game per day", ts),
            Cfg("scratch_prizes", Application.Services.Rewards.RewardConfig.DefaultScratchPrizes, "json", "Delivery scratch card prizes: type (WalletCredit/FlatDiscount/PercentDiscount/FreeDelivery/BetterLuck), value, weight", ts),
            Cfg("coin_conversion_rate", "10", "int", "Coins per ₹1 when converting old coins to Pezvo Cash", ts),
            Cfg("coin_conversion_message", Application.Services.Rewards.RewardConfig.DefaultConversionMessage, "string", "Notification after converting coins ({coins}, {rupees})", ts),
            Cfg("customer_nudge_body", "Hi {name}, ready for fresh laundry without the laundry day? Book your usual in a tap.", "string", "Win-back notification body ({name} replaced at runtime)", ts)
        );
    }

    private static AppConfig Cfg(string key, string value, string type, string desc, DateTime ts)
    {
        // Use deterministic GUIDs based on key name for stable seeding
        var id = new Guid(System.Security.Cryptography.MD5.HashData(
            System.Text.Encoding.UTF8.GetBytes($"appconfig_{key}")));
        return new AppConfig { Id = id, Key = key, Value = value, ValueType = type, Description = desc, UpdatedAt = ts };
    }
}
