using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddDiamondThresholdConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[] { new Guid("23beb063-82c2-a30f-edb0-9c46d45cc144"), "Coins needed for Diamond tier", "loyalty_diamond_threshold", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "3000", "int" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("23beb063-82c2-a30f-edb0-9c46d45cc144"));
        }
    }
}
