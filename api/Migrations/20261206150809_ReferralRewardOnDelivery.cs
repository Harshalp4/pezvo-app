using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class ReferralRewardOnDelivery : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("412aa49c-816c-a430-9e8a-9afad61dca2e"),
                columns: new[] { "Description", "Value" },
                values: new object[] { "Coins awarded per referral (both sides, after the first delivered order)", "500" });

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"),
                column: "Value",
                value: "You and your friend each get ₹50 in coins after their first delivery");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("412aa49c-816c-a430-9e8a-9afad61dca2e"),
                columns: new[] { "Description", "Value" },
                values: new object[] { "Coins awarded per referral (both sides)", "50" });

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"),
                column: "Value",
                value: "Both you and your friend get ₹50 off");
        }
    }
}
