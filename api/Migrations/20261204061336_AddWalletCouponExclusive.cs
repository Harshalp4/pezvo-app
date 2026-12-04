using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddWalletCouponExclusive : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[] { new Guid("e496ad7a-030a-9e6e-e795-fcd8b79689dd"), "Coupon OR wallet on one order: an order with a coupon/promo does not use the wallet", true, "wallet_coupon_exclusive", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("e496ad7a-030a-9e6e-e795-fcd8b79689dd"));
        }
    }
}
