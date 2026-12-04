using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddGiftCards : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "GiftCards",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Code = table.Column<string>(type: "character varying(20)", maxLength: 20, nullable: false),
                    Amount = table.Column<decimal>(type: "numeric(10,2)", precision: 10, scale: 2, nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    ExpiresAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    Note = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    RedeemedByUserId = table.Column<Guid>(type: "uuid", nullable: true),
                    RedeemedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_GiftCards", x => x.Id);
                    table.ForeignKey(
                        name: "FK_GiftCards_Users_RedeemedByUserId",
                        column: x => x.RedeemedByUserId,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.SetNull);
                });

            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("21c2461f-984b-60f2-c53d-6f7ef88f0c77"), "Festive banner start date (yyyy-MM-dd, optional)", true, "festive_banner_starts", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "", "string" },
                    { new Guid("3030d524-6804-0ec4-b5ee-2de94c24bc0a"), "Show the care promise card on the customer app", true, "care_promise_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" },
                    { new Guid("30aa8d17-d7f8-8750-4b73-6d157622c8c1"), "Festive banner subtitle", true, "festive_banner_subtitle", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Silks, sherwanis and lehengas cleaned with extra care", "string" },
                    { new Guid("3c96fac2-1977-7460-00b5-4cf58d648250"), "Festive banner title", true, "festive_banner_title", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Festive wardrobe care", "string" },
                    { new Guid("55effa3f-f052-3697-3506-0e6084fbbc83"), "Show the savings jar on the customer app", true, "savings_jar_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" },
                    { new Guid("9dab1caf-18e2-6c05-fc07-3ff32c23ed5f"), "Festive banner end date (yyyy-MM-dd, optional)", true, "festive_banner_ends", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "", "string" },
                    { new Guid("aa07601e-e618-e7fc-daf4-c1dc063d055b"), "Allow customers to redeem gift cards into their wallet", true, "gift_cards_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "false", "bool" },
                    { new Guid("bc0a6bc9-122e-f561-4988-b7023462702b"), "Care promise text", true, "care_promise_text", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Every item checked, cleaned with care and returned on time. Not happy? Free re-clean.", "string" },
                    { new Guid("eb50abec-602a-1bec-6864-b4f44ea1a6e4"), "Show the festive wardrobe-care banner on the customer app", true, "festive_banner_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "false", "bool" },
                    { new Guid("f03e373d-d2f7-62fb-cae9-105ad6cd732c"), "Care promise title", true, "care_promise_title", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Pezvo care promise", "string" },
                    { new Guid("f220b4e5-82c5-61c5-80dc-bc475438de49"), "Optional promo code the festive banner applies", true, "festive_banner_code", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "", "string" }
                });

            migrationBuilder.CreateIndex(
                name: "IX_GiftCards_Code",
                table: "GiftCards",
                column: "Code",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_GiftCards_CreatedAt",
                table: "GiftCards",
                column: "CreatedAt");

            migrationBuilder.CreateIndex(
                name: "IX_GiftCards_RedeemedByUserId",
                table: "GiftCards",
                column: "RedeemedByUserId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "GiftCards");

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("21c2461f-984b-60f2-c53d-6f7ef88f0c77"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("3030d524-6804-0ec4-b5ee-2de94c24bc0a"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("30aa8d17-d7f8-8750-4b73-6d157622c8c1"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("3c96fac2-1977-7460-00b5-4cf58d648250"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("55effa3f-f052-3697-3506-0e6084fbbc83"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9dab1caf-18e2-6c05-fc07-3ff32c23ed5f"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("aa07601e-e618-e7fc-daf4-c1dc063d055b"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("bc0a6bc9-122e-f561-4988-b7023462702b"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("eb50abec-602a-1bec-6864-b4f44ea1a6e4"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f03e373d-d2f7-62fb-cae9-105ad6cd732c"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f220b4e5-82c5-61c5-80dc-bc475438de49"));
        }
    }
}
