using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddBeforeAfterShowcaseConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[] { new Guid("f2cbb4e5-2df9-fb10-651b-4429ddc5ee76"), "Before/After quality showcase images (upload URLs via admin)", true, "before_after_showcase", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"title\":\"Formal Shirt \\u2014 Deep Stain Removal\",\"subtitle\":\"Premium wash + steam press\",\"before_image\":\"\",\"after_image\":\"\"}]", "json" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f2cbb4e5-2df9-fb10-651b-4429ddc5ee76"));
        }
    }
}
