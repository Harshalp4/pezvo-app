using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class ClearLegacyTestimonialsConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Legacy "testimonials" config held three invented quotes. Nothing reads it;
            // real reviews live in the Testimonials table (admin → Customer reviews).
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2d61dce6-0b75-96d3-ed27-76487d95da3c"),
                columns: new[] { "Description", "Value" },
                values: new object[] { "Legacy (unused): real reviews are in Admin → Customer reviews", "[]" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            // Only the description goes back. The invented quotes are not restored.
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2d61dce6-0b75-96d3-ed27-76487d95da3c"),
                column: "Description",
                value: "Customer testimonials on home screen");
        }
    }
}
