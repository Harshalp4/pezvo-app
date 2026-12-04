using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class UpdateBeforeAfterImages : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f2cbb4e5-2df9-fb10-651b-4429ddc5ee76"),
                column: "Value",
                value: "[{\"title\":\"Formal Shirt \\u2014 Deep Stain Removal\",\"subtitle\":\"Premium wash + steam press\",\"before_image\":\"https://pressoimages.blob.core.windows.net/presso/Gemini_Generated_Image_3f1bri3f1bri3f1b__1_-removebg-preview.png\",\"after_image\":\"https://pressoimages.blob.core.windows.net/presso/Gemini_Generated_Image_3f1bri3f1bri3f1b (2).png\"}]");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f2cbb4e5-2df9-fb10-651b-4429ddc5ee76"),
                column: "Value",
                value: "[{\"title\":\"Formal Shirt \\u2014 Deep Stain Removal\",\"subtitle\":\"Premium wash + steam press\",\"before_image\":\"\",\"after_image\":\"\"}]");
        }
    }
}
