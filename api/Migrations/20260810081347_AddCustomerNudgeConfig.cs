using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddCustomerNudgeConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("0f9648f4-b648-c759-cdfe-0cf5f25b8a51"), "Earliest local hour (24h) to send nudges", true, "customer_nudge_send_hour_start", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "10", "int" },
                    { new Guid("30cc4e30-96d5-110c-a5ce-a23d07502164"), "Nudge customers whose last order is older than this many days", true, "customer_nudge_inactive_days", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "21", "int" },
                    { new Guid("4ea7bb3c-9ed6-d861-f11e-f7477ce03b83"), "Win-back notification title", true, "customer_nudge_title", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "We miss you at Pezvo 👕", "string" },
                    { new Guid("603cf6aa-8774-5f55-55d2-23a63c6abc1e"), "Minimum days between win-back nudges to the same customer", true, "customer_nudge_cooldown_days", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "14", "int" },
                    { new Guid("7115f23d-ec57-edfd-efa1-b59d309ddcfe"), "Latest local hour (24h, exclusive) to send nudges", true, "customer_nudge_send_hour_end", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "20", "int" },
                    { new Guid("989eb562-0459-743e-8b8b-dbede95c7171"), "Local timezone offset in minutes (IST = 330)", true, "customer_nudge_tz_offset_min", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "330", "int" },
                    { new Guid("b060081f-224d-4feb-7faa-b3ea2ae3bf9e"), "Win-back notification body ({name} replaced at runtime)", true, "customer_nudge_body", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "Hi {name}, ready for fresh laundry without the laundry day? Book your usual in a tap.", "string" },
                    { new Guid("bd88f5d1-1c63-d642-5a28-c202a8681796"), "Master switch for automatic win-back nudges to inactive customers", true, "customer_nudge_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "false", "bool" },
                    { new Guid("d1ee6b23-40a1-a813-235b-d0a2d0713709"), "Max customers nudged per cycle (safety cap)", true, "customer_nudge_max_per_tick", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "50", "int" }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0f9648f4-b648-c759-cdfe-0cf5f25b8a51"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("30cc4e30-96d5-110c-a5ce-a23d07502164"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("4ea7bb3c-9ed6-d861-f11e-f7477ce03b83"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("603cf6aa-8774-5f55-55d2-23a63c6abc1e"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("7115f23d-ec57-edfd-efa1-b59d309ddcfe"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("989eb562-0459-743e-8b8b-dbede95c7171"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b060081f-224d-4feb-7faa-b3ea2ae3bf9e"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("bd88f5d1-1c63-d642-5a28-c202a8681796"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("d1ee6b23-40a1-a813-235b-d0a2d0713709"));
        }
    }
}
