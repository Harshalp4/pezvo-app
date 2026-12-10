using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddCareBadgeStyle : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "BadgeStyle",
                table: "Services",
                type: "character varying(10)",
                maxLength: 10,
                nullable: false,
                defaultValue: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000001"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000002"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000003"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000004"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000005"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000006"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000007"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000008"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000009"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-00000000000a"),
                column: "BadgeStyle",
                value: "ribbon");

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-00000000000b"),
                column: "BadgeStyle",
                value: "ribbon");

            // ── Seed: Premium Express gets an honest "Fastest · 24 hrs" badge ──
            // Only where no badge text was set yet, so admin edits survive.
            // Regular stays without a badge.
            migrationBuilder.Sql(@"
UPDATE ""ServiceTreatments"" SET ""BadgeText"" = 'Fastest · 24 hrs', ""ShowBadge"" = true, ""UpdatedAt"" = NOW()
 WHERE ""Code"" = 'express' AND (""BadgeText"" IS NULL OR btrim(""BadgeText"") = '');");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"
UPDATE ""ServiceTreatments"" SET ""BadgeText"" = NULL, ""ShowBadge"" = false
 WHERE ""Code"" = 'express' AND ""BadgeText"" = 'Fastest · 24 hrs';");

            migrationBuilder.DropColumn(
                name: "BadgeStyle",
                table: "Services");
        }
    }
}
