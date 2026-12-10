using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddCareLevelFeatures : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "AutoMostChosen",
                table: "ServiceTreatments",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<string>(
                name: "FeaturesJson",
                table: "ServiceTreatments",
                type: "jsonb",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ImageUrl",
                table: "ServiceTreatments",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000001"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000002"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000003"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000004"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000005"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000006"),
                columns: new[] { "AutoMostChosen", "FeaturesJson", "ImageUrl" },
                values: new object[] { false, null, null });

            // ── Seed: ticks and crosses for the ironing levels; honest badge ──
            // Only fills levels that have no list yet, so admin edits survive.
            // "Most chosen" was a claim, not data: it becomes "Recommended"
            // (admins can switch on the automatic, data-backed badge).
            migrationBuilder.Sql(@"
UPDATE ""ServiceTreatments"" t SET ""FeaturesJson"" = v.f::jsonb, ""UpdatedAt"" = NOW()
  FROM (VALUES
    ('regular', '[{""label"":""Dry iron"",""included"":true},{""label"":""Folded"",""included"":true},{""label"":""Steam press"",""included"":false},{""label"":""Hangers"",""included"":false}]'),
    ('premium', '[{""label"":""Steam press"",""included"":true},{""label"":""Crisp collar & cuffs"",""included"":true},{""label"":""Stain spot-check"",""included"":true},{""label"":""Hangers or folded"",""included"":true}]'),
    ('express', '[{""label"":""Everything in Premium"",""included"":true},{""label"":""Ready in 24 hrs"",""included"":true}]')
  ) AS v(code, f), ""Services"" s
 WHERE t.""ServiceId"" = s.""Id"" AND s.""Name"" = 'Steam Press'
   AND t.""Code"" = v.code AND t.""FeaturesJson"" IS NULL;

UPDATE ""ServiceTreatments"" SET ""BadgeText"" = 'Recommended', ""UpdatedAt"" = NOW()
 WHERE ""Code"" IS NOT NULL AND ""BadgeText"" = 'Most chosen';");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"
UPDATE ""ServiceTreatments"" SET ""BadgeText"" = 'Most chosen'
 WHERE ""Code"" = 'premium' AND ""BadgeText"" = 'Recommended';");

            migrationBuilder.DropColumn(
                name: "AutoMostChosen",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "FeaturesJson",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "ImageUrl",
                table: "ServiceTreatments");
        }
    }
}
