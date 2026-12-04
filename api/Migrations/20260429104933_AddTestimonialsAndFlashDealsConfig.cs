using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

#pragma warning disable CA1814 // Prefer jagged arrays over multidimensional

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddTestimonialsAndFlashDealsConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("1808c837-97ee-6836-382e-33001923b184"), "Flash deal offers on home screen", true, "flash_deals", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"title\":\"30% off dry clean\",\"code\":\"FLASH30\",\"discount\":\"30%\",\"duration_hours\":2,\"is_active\":true},{\"title\":\"20% off wash + iron\",\"code\":\"WASH20\",\"discount\":\"20%\",\"duration_hours\":3,\"is_active\":false}]", "json" },
                    { new Guid("2d61dce6-0b75-96d3-ed27-76487d95da3c"), "Customer testimonials on home screen", true, "testimonials", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "[{\"name\":\"Sneha Patil\",\"location\":\"Vashi, Navi Mumbai\",\"text\":\"Switched from my local dhobi to Pezvo 3 months ago. The quality is night and day. My husband's formal shirts look brand new every time!\",\"rating\":5,\"color\":\"#1B4D3E\"},{\"name\":\"Rahul Sharma\",\"location\":\"Kharghar, Navi Mumbai\",\"text\":\"Amazing 24h delivery! I book in the morning and get my clothes back next day. Perfect for my work shirts. Highly recommend!\",\"rating\":5,\"color\":\"#8B5CF6\"},{\"name\":\"Priya Desai\",\"location\":\"Panvel, Navi Mumbai\",\"text\":\"My silk sarees came back looking brand new. The dry cleaning quality is premium and prices are very reasonable. Love the coin rewards too!\",\"rating\":5,\"color\":\"#FF6B35\"}]", "json" }
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("1808c837-97ee-6836-382e-33001923b184"));

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2d61dce6-0b75-96d3-ed27-76487d95da3c"));
        }
    }
}
