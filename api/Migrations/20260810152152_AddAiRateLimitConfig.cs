using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddAiRateLimitConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("0110a333-77e3-f8b4-0507-6d7349ea9e59"), "Max AI messages per user per day", true, "ai_rate_per_day", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "150", "int" },
                    { new Guid("3049a0bd-8811-3af2-d0a5-d452b51cb8da"), "Enforce AI rate limits + global daily cap", true, "ai_rate_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" },
                    { new Guid("3085af32-e855-dcef-8c7f-e3123bd77594"), "Max AI messages per user per hour", true, "ai_rate_per_hour", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "60", "int" },
                    { new Guid("40be9482-caa5-db86-194a-640d04945567"), "Max AI messages across ALL users per day (wallet cap)", true, "ai_global_daily_cap", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "5000", "int" },
                    { new Guid("5fdb1aab-d5fd-337c-6039-5f37b01e7c79"), "Max characters allowed in an AI booking message", true, "ai_max_input_chars", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "300", "int" },
                    { new Guid("67661106-f2d9-583c-981a-8f8f0ed878c4"), "Max AI messages per user per minute", true, "ai_rate_per_min", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "15", "int" },
                    { new Guid("9ab1a486-4a77-554d-b9db-a23a621fb801"), "Comma-separated emails exempt from AI rate limits + cap", true, "ai_allowlist_emails", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "harshal.rpatil5@gmail.com", "string" }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0110a333-77e3-f8b4-0507-6d7349ea9e59"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("3049a0bd-8811-3af2-d0a5-d452b51cb8da"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("3085af32-e855-dcef-8c7f-e3123bd77594"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("40be9482-caa5-db86-194a-640d04945567"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("5fdb1aab-d5fd-337c-6039-5f37b01e7c79"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("67661106-f2d9-583c-981a-8f8f0ed878c4"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9ab1a486-4a77-554d-b9db-a23a621fb801"));
        }
    }
}
