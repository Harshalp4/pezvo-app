using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddBannersAndDynamicConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "Banners",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Title = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    Subtitle = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: false),
                    ImageUrl = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    Emoji = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: true),
                    GradientStart = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    GradientEnd = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    ActionType = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false, defaultValue: "none"),
                    ActionValue = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    DisplayOrder = table.Column<int>(type: "integer", nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    StartDate = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    EndDate = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Banners", x => x.Id);
                });

            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("05e5b57e-2b2e-7046-06ec-a1c40dd89a0c"), "Force users to update the app", "force_update", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "false", "bool" },
                    { new Guid("149e6edd-6591-e537-f107-00f075b255df"), "Daily streak coin rewards (day 1-7, repeats)", "streak_rewards", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[5,5,10,10,15,20,50]", "json" },
                    { new Guid("1898b9f7-1e0a-3320-e34d-99f48c6dce1e"), "Minimum app version (force update below this)", "min_app_version", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "1.0.0", "string" },
                    { new Guid("2258b1af-4152-7093-cc32-e9a41c15ea73"), "Announcement type: info / warning / success", "announcement_type", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "info", "string" },
                    { new Guid("2f9b6840-b0ac-d529-41e7-56b1c33bca2a"), "Referral share message ({code} replaced at runtime)", "refer_share_text", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Hey! I use Pezvo for laundry — it's amazing! 👕✨\n\nGet fresh laundry delivered to your door.\nUse my referral code and we both get ₹50 off!\n\nCode: {code}", "string" },
                    { new Guid("47202eb2-6a83-a777-7e1c-18bd6477dedd"), "Global announcement text (empty = hidden)", "announcement_text", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "", "string" },
                    { new Guid("5f61f22b-14a0-215d-b996-4efdb578f52b"), "Latest app version available", "latest_app_version", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "1.0.0", "string" },
                    { new Guid("78e6f762-e263-4074-0f7f-d40f31fa4ca9"), "How it works steps on home screen", "how_it_works", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"step\":\"STEP 1\",\"emoji\":\"📱\",\"label\":\"Schedule\"},{\"step\":\"STEP 2\",\"emoji\":\"🧺\",\"label\":\"We Clean\"},{\"step\":\"STEP 3\",\"emoji\":\"🚚\",\"label\":\"Delivered!\"}]", "json" },
                    { new Guid("9af0ff6f-ff57-96a6-1d51-d0774d9ac4f5"), "Support phone number", "contact_phone", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "+919876543210", "string" },
                    { new Guid("9da38cd9-64f1-9337-c9e7-2911664190e1"), "Order milestone config", "order_milestones", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"count\":1,\"name\":\"Welcome\",\"reward\":\"5% OFF\"},{\"count\":3,\"name\":\"Regular\",\"reward\":\"10% OFF\"},{\"count\":5,\"name\":\"Loyal\",\"reward\":\"15% OFF\"},{\"count\":10,\"name\":\"Super Fan\",\"reward\":\"20% OFF\"},{\"count\":25,\"name\":\"Platinum\",\"reward\":\"Free Pickup\"},{\"count\":50,\"name\":\"Legend\",\"reward\":\"25% OFF\"}]", "json" },
                    { new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"), "Referral banner subtitle", "refer_subtitle", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Both you and your friend get ₹50 off", "string" },
                    { new Guid("b5c00850-9420-4703-41b6-35ed29227ddd"), "Operating hours end (HH:mm)", "operating_end", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "21:00", "string" },
                    { new Guid("c32d4a25-374a-faad-75f7-0655f69b8788"), "Operating hours start (HH:mm)", "operating_start", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "08:00", "string" },
                    { new Guid("c5d596b9-1fb5-c13f-5720-e1e91aad4322"), "Business address", "contact_address", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Navi Mumbai, Maharashtra", "string" },
                    { new Guid("d9d04f69-8bc7-1638-5822-4ffc7432aab2"), "Support email", "contact_email", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "support@pezvo.com", "string" },
                    { new Guid("db4fe817-d836-5bd5-e46b-9779ef2fb9ba"), "Referral banner title", "refer_title", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Refer & Earn ₹50", "string" },
                    { new Guid("e7fb8ebc-8b3f-8733-84cb-6bff62afcb80"), "Trust strip badges on home screen", "trust_strip", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"icon\":\"flash_on\",\"label\":\"24h Delivery\",\"color\":\"#FF6B35\"},{\"icon\":\"eco\",\"label\":\"Eco-Friendly\",\"color\":\"#10B981\"},{\"icon\":\"verified_user\",\"label\":\"Free Re-wash\",\"color\":\"#3B82F6\"},{\"icon\":\"star\",\"label\":\"4.8 Rated\",\"color\":\"#F59E0B\"}]", "json" },
                    { new Guid("fd0027de-2f32-afcb-f409-cdffabda3de8"), "Spin wheel segment config (label, color, type, value, weight)", "spin_segments", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"label\":\"10% OFF\",\"color\":\"#10B981\",\"type\":\"PercentDiscount\",\"value\":10,\"weight\":10},{\"label\":\"Try Again\",\"color\":\"#6B7280\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":24},{\"label\":\"15% OFF\",\"color\":\"#8B5CF6\",\"type\":\"PercentDiscount\",\"value\":15,\"weight\":8},{\"label\":\"5% OFF\",\"color\":\"#EF4444\",\"type\":\"PercentDiscount\",\"value\":5,\"weight\":7},{\"label\":\"Try Again\",\"color\":\"#9CA3AF\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":24},{\"label\":\"25% OFF\",\"color\":\"#F59E0B\",\"type\":\"PercentDiscount\",\"value\":25,\"weight\":4},{\"label\":\"20% OFF\",\"color\":\"#3B82F6\",\"type\":\"PercentDiscount\",\"value\":20,\"weight\":5},{\"label\":\"Try Again\",\"color\":\"#6B7280\",\"type\":\"BetterLuck\",\"value\":0,\"weight\":18}]", "json" }
                });

            migrationBuilder.InsertData(
                table: "Banners",
                columns: new[] { "Id", "ActionType", "ActionValue", "CreatedAt", "DisplayOrder", "Emoji", "EndDate", "GradientEnd", "GradientStart", "ImageUrl", "IsActive", "StartDate", "Subtitle", "Title" },
                values: new object[,]
                {
                    { new Guid("a1000000-0000-0000-0000-000000000001"), "route", "/order/services", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), 1, "👕", null, "#2D7A5F", "#1B4D3E", null, true, null, "Crisp, fresh & ready to wear", "Wash + Iron" },
                    { new Guid("a1000000-0000-0000-0000-000000000002"), "route", "/order/services", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), 2, "✨", null, "#7C3AED", "#4C1D95", null, true, null, "Premium care for delicate fabrics", "Dry Cleaning" },
                    { new Guid("a1000000-0000-0000-0000-000000000003"), "route", "/order/services", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), 3, "⚡", null, "#F59E0B", "#B45309", null, true, null, "Get it back in 24 hours", "Express Delivery" },
                    { new Guid("a1000000-0000-0000-0000-000000000004"), "route", "/order/services", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), 4, "🛏️", null, "#06B6D4", "#0E7490", null, true, null, "Bedsheets, curtains & more", "Home Linen" }
                });

            migrationBuilder.CreateIndex(
                name: "IX_Banners_IsActive_DisplayOrder",
                table: "Banners",
                columns: new[] { "IsActive", "DisplayOrder" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "Banners");

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("05e5b57e-2b2e-7046-06ec-a1c40dd89a0c"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("149e6edd-6591-e537-f107-00f075b255df"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("1898b9f7-1e0a-3320-e34d-99f48c6dce1e"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2258b1af-4152-7093-cc32-e9a41c15ea73"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2f9b6840-b0ac-d529-41e7-56b1c33bca2a"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("47202eb2-6a83-a777-7e1c-18bd6477dedd"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("5f61f22b-14a0-215d-b996-4efdb578f52b"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("78e6f762-e263-4074-0f7f-d40f31fa4ca9"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9af0ff6f-ff57-96a6-1d51-d0774d9ac4f5"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9da38cd9-64f1-9337-c9e7-2911664190e1"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b5c00850-9420-4703-41b6-35ed29227ddd"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("c32d4a25-374a-faad-75f7-0655f69b8788"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("c5d596b9-1fb5-c13f-5720-e1e91aad4322"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("d9d04f69-8bc7-1638-5822-4ffc7432aab2"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("db4fe817-d836-5bd5-e46b-9779ef2fb9ba"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("e7fb8ebc-8b3f-8733-84cb-6bff62afcb80"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("fd0027de-2f32-afcb-f409-cdffabda3de8"));
        }
    }
}
