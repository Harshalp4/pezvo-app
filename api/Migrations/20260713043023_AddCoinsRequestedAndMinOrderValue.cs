using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddCoinsRequestedAndMinOrderValue : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "CoinsRequested",
                table: "Orders",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            // Seed the global minimum-order-value config (admin-editable in the
            // portal). "0" = no minimum, so behaviour is unchanged until an admin
            // raises it. OrderService reads this via AppConfig key "min_order_value".
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[] { new Guid("6d1b3f7a-2c84-4a1e-9e2b-0f5a6c7d8e90"), "Global minimum order value in rupees (service-charge floor applied to the subtotal before discounts). 0 = no minimum.", true, "min_order_value", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "0", "decimal" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("6d1b3f7a-2c84-4a1e-9e2b-0f5a6c7d8e90"));

            migrationBuilder.DropColumn(
                name: "CoinsRequested",
                table: "Orders");
        }
    }
}
