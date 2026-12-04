using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddBannerSchedulingAndStats : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "AppSlot",
                table: "Banners",
                type: "character varying(10)",
                maxLength: 10,
                nullable: false,
                defaultValue: "top");

            migrationBuilder.AddColumn<string>(
                name: "AuditLog",
                table: "Banners",
                type: "character varying(8000)",
                maxLength: 8000,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "CreatedByAdminId",
                table: "Banners",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "MediaType",
                table: "Banners",
                type: "character varying(10)",
                maxLength: 10,
                nullable: false,
                defaultValue: "image");

            migrationBuilder.AddColumn<Guid>(
                name: "PromoCodeId",
                table: "Banners",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "ShowOnApp",
                table: "Banners",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<bool>(
                name: "ShowOnWebsite",
                table: "Banners",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<DateTime>(
                name: "UpdatedAt",
                table: "Banners",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "UpdatedByAdminId",
                table: "Banners",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "VideoUrl",
                table: "Banners",
                type: "character varying(1000)",
                maxLength: 1000,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "WideImageUrl",
                table: "Banners",
                type: "character varying(1000)",
                maxLength: 1000,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "BannerDailyStats",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    BannerId = table.Column<Guid>(type: "uuid", nullable: false),
                    Date = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Surface = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false, defaultValue: "app"),
                    Views = table.Column<int>(type: "integer", nullable: false),
                    Clicks = table.Column<int>(type: "integer", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_BannerDailyStats", x => x.Id);
                    table.ForeignKey(
                        name: "FK_BannerDailyStats_Banners_BannerId",
                        column: x => x.BannerId,
                        principalTable: "Banners",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.UpdateData(
                table: "Banners",
                keyColumn: "Id",
                keyValue: new Guid("a1000000-0000-0000-0000-000000000001"),
                columns: new[] { "AppSlot", "AuditLog", "CreatedByAdminId", "MediaType", "PromoCodeId", "ShowOnApp", "UpdatedAt", "UpdatedByAdminId", "VideoUrl", "WideImageUrl" },
                values: new object[] { "top", null, null, "image", null, true, null, null, null, null });

            migrationBuilder.UpdateData(
                table: "Banners",
                keyColumn: "Id",
                keyValue: new Guid("a1000000-0000-0000-0000-000000000002"),
                columns: new[] { "AppSlot", "AuditLog", "CreatedByAdminId", "MediaType", "PromoCodeId", "ShowOnApp", "UpdatedAt", "UpdatedByAdminId", "VideoUrl", "WideImageUrl" },
                values: new object[] { "top", null, null, "image", null, true, null, null, null, null });

            migrationBuilder.UpdateData(
                table: "Banners",
                keyColumn: "Id",
                keyValue: new Guid("a1000000-0000-0000-0000-000000000003"),
                columns: new[] { "AppSlot", "AuditLog", "CreatedByAdminId", "MediaType", "PromoCodeId", "ShowOnApp", "UpdatedAt", "UpdatedByAdminId", "VideoUrl", "WideImageUrl" },
                values: new object[] { "top", null, null, "image", null, true, null, null, null, null });

            migrationBuilder.UpdateData(
                table: "Banners",
                keyColumn: "Id",
                keyValue: new Guid("a1000000-0000-0000-0000-000000000004"),
                columns: new[] { "AppSlot", "AuditLog", "CreatedByAdminId", "MediaType", "PromoCodeId", "ShowOnApp", "UpdatedAt", "UpdatedByAdminId", "VideoUrl", "WideImageUrl" },
                values: new object[] { "top", null, null, "image", null, true, null, null, null, null });

            migrationBuilder.CreateIndex(
                name: "IX_BannerDailyStats_BannerId_Date_Surface",
                table: "BannerDailyStats",
                columns: new[] { "BannerId", "Date", "Surface" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "BannerDailyStats");

            migrationBuilder.DropColumn(
                name: "AppSlot",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "AuditLog",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "CreatedByAdminId",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "MediaType",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "PromoCodeId",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "ShowOnApp",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "ShowOnWebsite",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "UpdatedAt",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "UpdatedByAdminId",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "VideoUrl",
                table: "Banners");

            migrationBuilder.DropColumn(
                name: "WideImageUrl",
                table: "Banners");
        }
    }
}
