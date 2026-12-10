using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddCareLevels : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_ServiceTreatments_ServiceId",
                table: "ServiceTreatments");

            migrationBuilder.AddColumn<string>(
                name: "BadgeText",
                table: "ServiceTreatments",
                type: "character varying(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Benefits",
                table: "ServiceTreatments",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "Code",
                table: "ServiceTreatments",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "CoinMultiplier",
                table: "ServiceTreatments",
                type: "numeric(5,2)",
                precision: 5,
                scale: 2,
                nullable: false,
                defaultValue: 1.0m);

            migrationBuilder.AddColumn<bool>(
                name: "IsDefault",
                table: "ServiceTreatments",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<bool>(
                name: "ShowBadge",
                table: "ServiceTreatments",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<int>(
                name: "TurnaroundHours",
                table: "ServiceTreatments",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "CareLevelsEnabled",
                table: "Services",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<string>(
                name: "DisplayName",
                table: "Services",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "CareCoinMultiplier",
                table: "Orders",
                type: "numeric(5,2)",
                precision: 5,
                scale: 2,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "CareLevelCode",
                table: "Orders",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "CareLevelName",
                table: "Orders",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "CareTurnaroundHours",
                table: "Orders",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "CareLevelCode",
                table: "OrderItems",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "CoinMultiplier",
                table: "OrderItems",
                type: "numeric(5,2)",
                precision: 5,
                scale: 2,
                nullable: false,
                defaultValue: 1.0m);

            migrationBuilder.AddColumn<string>(
                name: "CareLevelCode",
                table: "GarmentPieces",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "GarmentTypeTreatmentPrices",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    GarmentTypeId = table.Column<Guid>(type: "uuid", nullable: false),
                    ServiceTreatmentId = table.Column<Guid>(type: "uuid", nullable: false),
                    Price = table.Column<decimal>(type: "numeric(10,2)", precision: 10, scale: 2, nullable: false),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_GarmentTypeTreatmentPrices", x => x.Id);
                    table.ForeignKey(
                        name: "FK_GarmentTypeTreatmentPrices_GarmentTypes_GarmentTypeId",
                        column: x => x.GarmentTypeId,
                        principalTable: "GarmentTypes",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_GarmentTypeTreatmentPrices_ServiceTreatments_ServiceTreatme~",
                        column: x => x.ServiceTreatmentId,
                        principalTable: "ServiceTreatments",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000001"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000002"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000003"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000004"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000005"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "ServiceTreatments",
                keyColumn: "Id",
                keyValue: new Guid("30000000-0000-0000-0000-000000000006"),
                columns: new[] { "BadgeText", "Benefits", "Code", "CoinMultiplier", "IsDefault", "ShowBadge", "TurnaroundHours" },
                values: new object[] { null, null, null, 1.0m, false, false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000001"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000002"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000003"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000004"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000005"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000006"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000007"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000008"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-000000000009"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-00000000000a"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.UpdateData(
                table: "Services",
                keyColumn: "Id",
                keyValue: new Guid("10000000-0000-0000-0000-00000000000b"),
                columns: new[] { "CareLevelsEnabled", "DisplayName" },
                values: new object[] { false, null });

            migrationBuilder.CreateIndex(
                name: "IX_ServiceTreatments_ServiceId_Code",
                table: "ServiceTreatments",
                columns: new[] { "ServiceId", "Code" },
                unique: true,
                filter: "\"Code\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_GarmentTypeTreatmentPrices_GarmentTypeId_ServiceTreatmentId",
                table: "GarmentTypeTreatmentPrices",
                columns: new[] { "GarmentTypeId", "ServiceTreatmentId" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_GarmentTypeTreatmentPrices_ServiceTreatmentId",
                table: "GarmentTypeTreatmentPrices",
                column: "ServiceTreatmentId");

            // ── Seed: care levels for ironing only ─────────────────────────
            // Live catalogue: "Steam Press" (60000000-…-0002). Customer-facing
            // name becomes "Ironing (Steam Press)" via DisplayName; Name stays
            // "Steam Press" because garment routes, the website and old app
            // builds match on it. Other services keep one price.
            migrationBuilder.Sql(@"
DO $$
DECLARE sid uuid;
BEGIN
  SELECT ""Id"" INTO sid FROM ""Services""
   WHERE ""Id"" = '60000000-0000-0000-0000-000000000002' OR ""Name"" = 'Steam Press'
   ORDER BY (""Id"" = '60000000-0000-0000-0000-000000000002') DESC, ""IsActive"" DESC, ""SortOrder""
   LIMIT 1;
  IF sid IS NULL THEN RETURN; END IF;

  INSERT INTO ""ServiceTreatments""
    (""Id"", ""ServiceId"", ""Name"", ""Description"", ""PriceMultiplier"", ""SortOrder"", ""IsActive"",
     ""CreatedAt"", ""UpdatedAt"", ""Code"", ""Benefits"", ""TurnaroundHours"", ""CoinMultiplier"",
     ""IsDefault"", ""BadgeText"", ""ShowBadge"")
  VALUES
    ('31000000-0000-0000-0000-000000000001', sid, 'Regular', 'Dry iron, folded', 0.80, 1, true,
     NOW(), NOW(), 'regular', 'Dry iron, folded', 48, 1.00, false, NULL, false),
    ('31000000-0000-0000-0000-000000000002', sid, 'Premium',
     'Steam press, crisp collar & cuffs, stain spot-check, on hangers or folded', 1.15, 2, true,
     NOW(), NOW(), 'premium', 'Steam press, crisp collar & cuffs, stain spot-check, on hangers or folded',
     48, 2.00, true, 'Most chosen', true),
    ('31000000-0000-0000-0000-000000000003', sid, 'Premium Express',
     'Everything in Premium, ready in 24 hrs', 1.70, 3, true,
     NOW(), NOW(), 'express', 'Everything in Premium, ready in 24 hrs', 24, 2.00, false, NULL, false)
  ON CONFLICT DO NOTHING;

  UPDATE ""Services""
     SET ""CareLevelsEnabled"" = true,
         ""DisplayName"" = COALESCE(""DisplayName"", 'Ironing (Steam Press)'),
         ""UpdatedAt"" = NOW()
   WHERE ""Id"" = sid;
END $$;");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"
UPDATE ""OrderItems"" SET ""ServiceTreatmentId"" = NULL
 WHERE ""ServiceTreatmentId"" IN (SELECT ""Id"" FROM ""ServiceTreatments"" WHERE ""Code"" IS NOT NULL);
DELETE FROM ""ServiceTreatments"" WHERE ""Code"" IS NOT NULL;");

            migrationBuilder.DropTable(
                name: "GarmentTypeTreatmentPrices");

            migrationBuilder.DropIndex(
                name: "IX_ServiceTreatments_ServiceId_Code",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "BadgeText",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "Benefits",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "Code",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "CoinMultiplier",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "IsDefault",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "ShowBadge",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "TurnaroundHours",
                table: "ServiceTreatments");

            migrationBuilder.DropColumn(
                name: "CareLevelsEnabled",
                table: "Services");

            migrationBuilder.DropColumn(
                name: "DisplayName",
                table: "Services");

            migrationBuilder.DropColumn(
                name: "CareCoinMultiplier",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "CareLevelCode",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "CareLevelName",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "CareTurnaroundHours",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "CareLevelCode",
                table: "OrderItems");

            migrationBuilder.DropColumn(
                name: "CoinMultiplier",
                table: "OrderItems");

            migrationBuilder.DropColumn(
                name: "CareLevelCode",
                table: "GarmentPieces");

            migrationBuilder.CreateIndex(
                name: "IX_ServiceTreatments_ServiceId",
                table: "ServiceTreatments",
                column: "ServiceId");
        }
    }
}
