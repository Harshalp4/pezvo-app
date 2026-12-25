using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class RewardsInRupees : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<decimal>(
                name: "TotalRupeesEarned",
                table: "UserStreaks",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<DateTime>(
                name: "CreditedAt",
                table: "Referrals",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "FriendRewardRupees",
                table: "Referrals",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<DateTime>(
                name: "QualifyingNotifiedAt",
                table: "Referrals",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ReminderSentAt",
                table: "Referrals",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "RewardRupees",
                table: "Referrals",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<decimal>(
                name: "CashbackAmount",
                table: "Orders",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<decimal>(
                name: "GoldenHourRupees",
                table: "Orders",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.AddColumn<decimal>(
                name: "RupeesAwarded",
                table: "GamePlays",
                type: "numeric(10,2)",
                precision: 10,
                scale: 2,
                nullable: false,
                defaultValue: 0m);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0cb65619-72d7-fd58-d2ab-e899c53f268b"),
                column: "Description",
                value: "Legacy (coins retired): see cashback_percent");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("149e6edd-6591-e537-f107-00f075b255df"),
                column: "Description",
                value: "Legacy (coins retired): see streak_rewards_rupees");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("23beb063-82c2-a30f-edb0-9c46d45cc144"),
                column: "Description",
                value: "Legacy (tiers removed)");


            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("412aa49c-816c-a430-9e8a-9afad61dca2e"),
                column: "Description",
                value: "Legacy (coins retired): see referral_reward_rupees");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("432f5030-e44a-3381-ed39-0e1b8906193f"),
                column: "Description",
                value: "Legacy (tiers removed)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("63ad6ab4-9a63-555c-4149-b336d6026e9d"),
                column: "Description",
                value: "Mark one pickup slot per day as Golden Hour (bonus Pezvo Cash)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("6ad2d067-73b6-27be-9de3-28ecba0ce476"),
                column: "Description",
                value: "Legacy (coins retired): rupees per coin");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("981f3ec9-cae7-dc71-e33f-64cca00bcbc6"),
                column: "Description",
                value: "Legacy (tiers removed)");



            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("fb932093-07ca-19d6-a26f-ee39cbdd8e71"),
                column: "Description",
                value: "Legacy (coins retired): see golden_hour_rupees");

            // New reward keys. Admin Settings may already have saved some of
            // them (random ids), so insert by Key and never overwrite — except
            // wallet_max_percent_per_order: the owner wants a flat ₹75 per order,
            // so any old % limit is switched off (0).
            var rows = new (Guid Id, string Description, string Key, string Value, string Type)[]
            {
                (new Guid("059df908-ba0b-6ec6-076f-8551c4e7df9f"), "Coins per ₹1 when converting old coins to Pezvo Cash", "coin_conversion_rate", "10", "int"),
                (new Guid("06c1a768-88db-83ca-b0cd-e762db134d14"), "Refer & earn: release the reward when the qualifying order is delivered or placed", "referral_credit_on", "delivered", "string"),
                (new Guid("07c09650-5a22-27a2-75ee-c12bf8c7f392"), "Golden hour bonus in Pezvo Cash, ₹ (0 = off)", "golden_hour_rupees", "10", "int"),
                (new Guid("0f945625-e9d0-3cb9-6488-ecaf1c9f3568"), "Most Pezvo Cash one game play can win, ₹", "game_max_rupees_per_play", "2", "int"),
                (new Guid("45243875-2afd-ba04-2caa-f30e5f1778c3"), "Welcome money for new customers, ₹ (0 = off)", "welcome_wallet_amount", "300", "decimal"),
                (new Guid("5f579d36-79cd-fe78-4a48-df7875685ccd"), "Refer & earn: friend's order must be at least ₹ (after discounts, before Pezvo Cash)", "referral_min_order_rupees", "299", "decimal"),
                (new Guid("7181022b-a442-d154-0f23-85a9f15dd519"), "Welcome money expires after N days (0 = never)", "welcome_wallet_expiry_days", "90", "int"),
                (new Guid("801b9815-0c66-0431-2082-6a1094a35bb2"), "Refer & earn: ₹ for the friend who joined (0 = none; they get welcome money)", "referral_friend_reward_rupees", "0", "decimal"),
                (new Guid("9829a943-631f-9ed1-89db-a48cd37b1d13"), "Remind the referrer when the friend hasn't ordered after N days (0 = off)", "referral_reminder_days", "7", "int"),
                (new Guid("9efcde83-e523-fb13-5900-4a5fe7f7f349"), "Most Pezvo Cash one order can use, ₹ (0 = no ₹ limit)", "wallet_max_rupees_per_order", "75", "decimal"),
                (new Guid("a9d156e1-3206-61e2-6b40-fea9807488b7"), "Cashback in Pezvo Cash, % of what the customer paid on a delivered order (0 = off)", "cashback_percent", "1", "decimal"),
                (new Guid("aa90201d-7886-e721-56cd-e6f05a412363"), "Daily check-in Pezvo Cash, ₹ per day (day 1..N, last repeats)", "streak_rewards_rupees", "[1,1,2,2,3,5,10]", "json"),
                (new Guid("b4b18874-4ec3-e88f-34d0-53b0e649d096"), "Plays per game per day", "game_max_plays_per_day", "3", "int"),
                (new Guid("b5db6a31-04fa-830d-4a82-dfdb969b8cc0"), "Most Pezvo Cash one order can use, % of items (0 = no % limit)", "wallet_max_percent_per_order", "0", "decimal"),
                (new Guid("b92c8250-56d9-0156-4282-409863792151"), "Most Pezvo Cash games can win per customer per day, ₹ (all games)", "game_max_rupees_per_day", "5", "int"),
                (new Guid("d0d00082-697e-6f99-323d-e1ef70e7ed71"), "Games on/off", "games_enabled", "true", "bool"),
                (new Guid("d614ac4e-b7b5-986e-3866-41756bc7734b"), "Refer & earn: ₹ for the person who shared the code", "referral_reward_rupees", "100", "decimal"),
                (new Guid("dddb8cd0-ee73-209d-1643-80a11d0bf7a7"), "Notification after converting coins ({coins}, {rupees})", "coin_conversion_message", "Your {coins} coins are now ₹{rupees} in Pezvo Cash. Use it on your next order.", "string"),
                (new Guid("f830cb65-f02f-2ca0-6ed9-e021cc64cd31"), "Delivery scratch card prizes: type (WalletCredit/FlatDiscount/PercentDiscount/FreeDelivery/BetterLuck), value, weight", "scratch_prizes", "[{\"type\":\"WalletCredit\",\"value\":10,\"weight\":30},{\"type\":\"WalletCredit\",\"value\":20,\"weight\":20},{\"type\":\"WalletCredit\",\"value\":50,\"weight\":8},{\"type\":\"WalletCredit\",\"value\":5,\"weight\":20},{\"type\":\"PercentDiscount\",\"value\":10,\"weight\":12},{\"type\":\"BetterLuck\",\"value\":0,\"weight\":10}]", "json"),
            };
            static string Q(string v) => "'" + v.Replace("'", "''") + "'";
            foreach (var r in rows)
            {
                var onConflict = r.Key == "wallet_max_percent_per_order"
                    ? "UPDATE SET \"Value\" = '0', \"UpdatedAt\" = now()"
                    : "NOTHING";
                migrationBuilder.Sql(
                    "INSERT INTO \"AppConfigs\" (\"Id\", \"Description\", \"IsActive\", \"Key\", \"UpdatedAt\", \"Value\", \"ValueType\") " +
                    $"VALUES ('{r.Id}', {Q(r.Description)}, TRUE, {Q(r.Key)}, TIMESTAMPTZ '2026-01-01 00:00:00+00', {Q(r.Value)}, {Q(r.Type)}) " +
                    $"ON CONFLICT (\"Key\") DO {onConflict};");
            }

            // Refer & earn texts: replace the old "₹50 each in coins" wording,
            // but only where it was never edited in admin.
            migrationBuilder.Sql("UPDATE \"AppConfigs\" SET \"Value\" = 'Refer & Earn ₹100' WHERE \"Key\" = 'refer_title' AND \"Value\" = 'Refer & Earn ₹50';");
            migrationBuilder.Sql("UPDATE \"AppConfigs\" SET \"Value\" = 'Get ₹100 Pezvo Cash when your friend''s first order of ₹299+ is delivered' WHERE \"Key\" = 'refer_subtitle' AND \"Value\" = 'You and your friend each get ₹50 in coins after their first delivery';");
            migrationBuilder.Sql("UPDATE \"AppConfigs\" SET \"Value\" = replace(\"Value\", 'Use my referral code and we both get ₹50 off!', 'Sign up with my code and get welcome money for your first order.') WHERE \"Key\" = 'refer_share_text' AND \"Value\" LIKE '%we both get ₹50 off!%';");

            // Referrals move to rupees. Held (Pending) and waiting-for-check ones
            // keep their status and now carry the new ₹ reward for the referrer
            // only (friend 0). Coin referrals already paid show their coin value
            // in rupees (500 coins = ₹50 at 10 coins per ₹1) for history.
            migrationBuilder.Sql(@"UPDATE ""Referrals"" SET ""RewardRupees"" = COALESCE((SELECT CASE WHEN ""Value"" ~ '^[0-9]+(\.[0-9]+)?$' THEN floor(""Value""::numeric) END FROM ""AppConfigs"" WHERE ""Key"" = 'referral_reward_rupees'), 100), ""FriendRewardRupees"" = 0 WHERE ""Status"" IN (0, 3);");
            migrationBuilder.Sql(@"UPDATE ""Referrals"" SET ""RewardRupees"" = floor(""CoinsEarned"" / 10.0), ""FriendRewardRupees"" = floor(""CoinsEarned"" / 10.0), ""CreditedAt"" = COALESCE(""CheckedAt"", ""UpdatedAt"") WHERE ""Status"" = 1 AND ""CoinsEarned"" > 0;");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("059df908-ba0b-6ec6-076f-8551c4e7df9f"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("06c1a768-88db-83ca-b0cd-e762db134d14"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("07c09650-5a22-27a2-75ee-c12bf8c7f392"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0f945625-e9d0-3cb9-6488-ecaf1c9f3568"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("45243875-2afd-ba04-2caa-f30e5f1778c3"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("5f579d36-79cd-fe78-4a48-df7875685ccd"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("7181022b-a442-d154-0f23-85a9f15dd519"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("801b9815-0c66-0431-2082-6a1094a35bb2"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9829a943-631f-9ed1-89db-a48cd37b1d13"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9efcde83-e523-fb13-5900-4a5fe7f7f349"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("a9d156e1-3206-61e2-6b40-fea9807488b7"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("aa90201d-7886-e721-56cd-e6f05a412363"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b4b18874-4ec3-e88f-34d0-53b0e649d096"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b5db6a31-04fa-830d-4a82-dfdb969b8cc0"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b92c8250-56d9-0156-4282-409863792151"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("d0d00082-697e-6f99-323d-e1ef70e7ed71"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("d614ac4e-b7b5-986e-3866-41756bc7734b"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("dddb8cd0-ee73-209d-1643-80a11d0bf7a7"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f830cb65-f02f-2ca0-6ed9-e021cc64cd31"));

            migrationBuilder.DropColumn(
                name: "TotalRupeesEarned",
                table: "UserStreaks");

            migrationBuilder.DropColumn(
                name: "CreditedAt",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "FriendRewardRupees",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "QualifyingNotifiedAt",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "ReminderSentAt",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "RewardRupees",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "CashbackAmount",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "GoldenHourRupees",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "RupeesAwarded",
                table: "GamePlays");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0cb65619-72d7-fd58-d2ab-e899c53f268b"),
                column: "Description",
                value: "Percent of order earned as coins");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("149e6edd-6591-e537-f107-00f075b255df"),
                column: "Description",
                value: "Daily streak coin rewards (day 1-7, repeats)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("23beb063-82c2-a30f-edb0-9c46d45cc144"),
                column: "Description",
                value: "Coins needed for Diamond tier");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2f9b6840-b0ac-d529-41e7-56b1c33bca2a"),
                column: "Value",
                value: "Hey! I use Pezvo for laundry — it's amazing! 👕✨\n\nGet fresh laundry delivered to your door.\nUse my referral code and we both get ₹50 off!\n\nCode: {code}");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("412aa49c-816c-a430-9e8a-9afad61dca2e"),
                column: "Description",
                value: "Coins awarded per referral (both sides, after the first delivered order)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("432f5030-e44a-3381-ed39-0e1b8906193f"),
                column: "Description",
                value: "Coins needed for Gold tier");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("63ad6ab4-9a63-555c-4149-b336d6026e9d"),
                column: "Description",
                value: "Mark one pickup slot per day as Golden Hour (bonus coins)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("6ad2d067-73b6-27be-9de3-28ecba0ce476"),
                column: "Description",
                value: "Rupees per coin (10 coins = ₹1)");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("981f3ec9-cae7-dc71-e33f-64cca00bcbc6"),
                column: "Description",
                value: "Coins needed for Platinum tier");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"),
                column: "Value",
                value: "You and your friend each get ₹50 in coins after their first delivery");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("db4fe817-d836-5bd5-e46b-9779ef2fb9ba"),
                column: "Value",
                value: "Refer & Earn ₹50");

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("fb932093-07ca-19d6-a26f-ee39cbdd8e71"),
                column: "Description",
                value: "Bonus coins awarded on delivery for a Golden Hour pickup");
        }
    }
}
