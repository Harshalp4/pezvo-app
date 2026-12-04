using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddOrderGuardConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("24a56df6-9cc5-cb8c-24e1-2e257dfd5c1d"), "Max orders a customer can have in progress at once", true, "order_max_active_per_user", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "5", "int" },
                    { new Guid("68e51a7a-efa2-e4b5-983d-3bc830da3439"), "Enforce order abuse guards (active-order cap + cancellation throttle)", true, "order_guard_enabled", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" },
                    { new Guid("968ab3bc-3d31-5711-b72f-72b931a0c7dc"), "Look-back window (days) for counting recent cancellations", true, "order_cancel_window_days", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "30", "int" },
                    { new Guid("9c0416f2-d6ab-10ba-d3da-c0655f64115f"), "Comma-separated emails exempt from order abuse guards", true, "order_guard_allowlist_emails", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "harshal.rpatil5@gmail.com", "string" },
                    { new Guid("ebb1371a-22bf-270e-b115-20f50f24a914"), "Cancellations within the window that pause new bookings", true, "order_cancel_threshold", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "5", "int" }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("24a56df6-9cc5-cb8c-24e1-2e257dfd5c1d"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("68e51a7a-efa2-e4b5-983d-3bc830da3439"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("968ab3bc-3d31-5711-b72f-72b931a0c7dc"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9c0416f2-d6ab-10ba-d3da-c0655f64115f"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ebb1371a-22bf-270e-b115-20f50f24a914"));
        }
    }
}
