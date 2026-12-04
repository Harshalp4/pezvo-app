using System.Globalization;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <summary>
    /// Splits the two mega-services from AddAquawashCatalog (Dry Clean
    /// holding shoes, carpet, soft toys, sofa, etc.) into seven dedicated
    /// services so each has a clear operational pipeline:
    ///   1. Dry Clean       — garments only
    ///   2. Steam Press     — no-wash press, Sherwani corrected to ₹229
    ///   3. Home Linen      — blankets, bedsheets, curtains, pillow covers
    ///   4. Shoe Cleaning   — wash + sanitize
    ///   5. Leather Care    — jackets, future bags
    ///   6. Soft Toy Clean  — small/medium/large
    ///   7. Carpet & Sofa   — per sqft / per seat pricing
    /// Old services are soft-deleted (IsActive=false) so historical
    /// OrderItem FK references stay valid.
    /// </summary>
    public partial class SegregateCatalogIntoServices : Migration
    {
        // Service IDs use the 60000000-… prefix; garment IDs 70000000-svc-item.
        private const string DryClean = "60000000-0000-0000-0000-000000000001";
        private const string SteamPress = "60000000-0000-0000-0000-000000000002";
        private const string HomeLinen = "60000000-0000-0000-0000-000000000003";
        private const string ShoeCleaning = "60000000-0000-0000-0000-000000000004";
        private const string LeatherCare = "60000000-0000-0000-0000-000000000005";
        private const string SoftToy = "60000000-0000-0000-0000-000000000006";
        private const string CarpetSofa = "60000000-0000-0000-0000-000000000007";

        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Hide every previous service so the catalog only shows the
            // segregated set. Existing OrderItem rows keep their FKs.
            migrationBuilder.Sql(@"UPDATE ""Services"" SET ""IsActive"" = false;");

            InsertService(migrationBuilder, DryClean,
                "Dry Clean", "Premium dry cleaning for garments", "clothes", 79, "✨", 1);
            InsertService(migrationBuilder, SteamPress,
                "Steam Press", "Light steam press, no wash", "clothes", 19, "♨️", 2);
            InsertService(migrationBuilder, HomeLinen,
                "Home Linen", "Blankets, bedsheets, curtains & covers", "home_linen", 49, "🛏️", 3);
            InsertService(migrationBuilder, ShoeCleaning,
                "Shoe Cleaning", "Wash + deodorise, 48–72h turnaround", "specialty", 249, "👟", 4);
            InsertService(migrationBuilder, LeatherCare,
                "Leather Care", "Leather jackets & accessories", "specialty", 399, "🧥", 5);
            InsertService(migrationBuilder, SoftToy,
                "Soft Toy Cleaning", "Sanitised wash by size", "specialty", 49, "🧸", 6);
            InsertService(migrationBuilder, CarpetSofa,
                "Carpet & Sofa", "Per sqft / per seat", "specialty", 49, "🛋️", 7);

            // ── Dry Clean (garments) ────────────────────────────────────────
            int s = 1;
            G(migrationBuilder, "70000000-0000-0001-0000-000000000001", DryClean, "Shirt", 79m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000002", DryClean, "Pant", 79m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000003", DryClean, "Jeans", 99m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000004", DryClean, "Blazer (Normal)", 229m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000005", DryClean, "Blazer (Heavy)", 259m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000006", DryClean, "Saree (Normal)", 169m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000007", DryClean, "Saree (Heavy)", 209m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000008", DryClean, "Saree (Diamond)", 249m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-000000000009", DryClean, "Saree (Navvari)", 199m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-00000000000a", DryClean, "Blouse / Top", 49m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-00000000000b", DryClean, "Lehenga/Gown/Anarkali (Normal)", 309m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-00000000000c", DryClean, "Lehenga/Gown/Anarkali (Heavy)", 509m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-00000000000d", DryClean, "Sherwani", 309m, s++);
            G(migrationBuilder, "70000000-0000-0001-0000-00000000000e", DryClean, "Tie", 59m, s++);

            // ── Steam Press (no wash) ───────────────────────────────────────
            s = 1;
            G(migrationBuilder, "70000000-0000-0002-0000-000000000001", SteamPress, "Shirt", 19m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000002", SteamPress, "Pant", 19m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000003", SteamPress, "Jeans", 29m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000004", SteamPress, "Blazer", 69m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000005", SteamPress, "Saree (Normal)", 59m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000006", SteamPress, "Saree (Heavy)", 79m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000007", SteamPress, "Saree (Diamond)", 109m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000008", SteamPress, "Saree (Navvari)", 109m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-000000000009", SteamPress, "Saree (Roll Press)", 109m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-00000000000a", SteamPress, "Blouse / Top", 19m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-00000000000b", SteamPress, "Kids Cloth (Below 12)", 19m, s++);
            G(migrationBuilder, "70000000-0000-0002-0000-00000000000c", SteamPress, "Lehenga/Gown/Anarkali", 149m, s++);
            // Sherwani steam-press corrected from ₹200 to ₹229.
            G(migrationBuilder, "70000000-0000-0002-0000-00000000000d", SteamPress, "Sherwani", 229m, s++);

            // ── Home Linen ──────────────────────────────────────────────────
            s = 1;
            G(migrationBuilder, "70000000-0000-0003-0000-000000000001", HomeLinen, "Blanket (Single)", 259m, s++);
            G(migrationBuilder, "70000000-0000-0003-0000-000000000002", HomeLinen, "Blanket (Double)", 309m, s++);
            G(migrationBuilder, "70000000-0000-0003-0000-000000000003", HomeLinen, "Bedsheet (Single)", 159m, s++);
            G(migrationBuilder, "70000000-0000-0003-0000-000000000004", HomeLinen, "Bedsheet (Double)", 259m, s++);
            G(migrationBuilder, "70000000-0000-0003-0000-000000000005", HomeLinen, "Curtain", 49m, s++);
            G(migrationBuilder, "70000000-0000-0003-0000-000000000006", HomeLinen, "Pillow Cover", 49m, s++);

            // ── Shoe Cleaning ──────────────────────────────────────────────
            G(migrationBuilder, "70000000-0000-0004-0000-000000000001", ShoeCleaning, "Shoes Wash", 249m, 1);

            // ── Leather Care ──────────────────────────────────────────────
            G(migrationBuilder, "70000000-0000-0005-0000-000000000001", LeatherCare, "Leather Jacket", 399m, 1);

            // ── Soft Toy Cleaning ─────────────────────────────────────────
            G(migrationBuilder, "70000000-0000-0006-0000-000000000001", SoftToy, "Soft Toy (Small)", 49m, 1);
            G(migrationBuilder, "70000000-0000-0006-0000-000000000002", SoftToy, "Soft Toy (Medium)", 99m, 2);
            G(migrationBuilder, "70000000-0000-0006-0000-000000000003", SoftToy, "Soft Toy (Large)", 149m, 3);

            // ── Carpet & Sofa ─────────────────────────────────────────────
            G(migrationBuilder, "70000000-0000-0007-0000-000000000001", CarpetSofa, "Carpet (per sqft)", 49m, 1);
            G(migrationBuilder, "70000000-0000-0007-0000-000000000002", CarpetSofa, "Sofa Cover (per seat)", 99m, 2);
        }

        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"
                DELETE FROM ""GarmentTypes"" WHERE ""ServiceId"" IN (
                    '60000000-0000-0000-0000-000000000001'::uuid,
                    '60000000-0000-0000-0000-000000000002'::uuid,
                    '60000000-0000-0000-0000-000000000003'::uuid,
                    '60000000-0000-0000-0000-000000000004'::uuid,
                    '60000000-0000-0000-0000-000000000005'::uuid,
                    '60000000-0000-0000-0000-000000000006'::uuid,
                    '60000000-0000-0000-0000-000000000007'::uuid
                );
                DELETE FROM ""Services"" WHERE ""Id"" IN (
                    '60000000-0000-0000-0000-000000000001'::uuid,
                    '60000000-0000-0000-0000-000000000002'::uuid,
                    '60000000-0000-0000-0000-000000000003'::uuid,
                    '60000000-0000-0000-0000-000000000004'::uuid,
                    '60000000-0000-0000-0000-000000000005'::uuid,
                    '60000000-0000-0000-0000-000000000006'::uuid,
                    '60000000-0000-0000-0000-000000000007'::uuid
                );
                -- Re-activate the previous Aquawash mega-services so the
                -- catalog falls back to the prior state.
                UPDATE ""Services"" SET ""IsActive"" = true
                WHERE ""Id"" IN (
                    '40000000-0000-0000-0000-000000000001'::uuid,
                    '40000000-0000-0000-0000-000000000002'::uuid
                );
            ");
        }

        private static void InsertService(MigrationBuilder mb, string id, string name,
            string description, string category, decimal price, string emoji, int sortOrder)
        {
            mb.Sql($@"
                INSERT INTO ""Services"" (""Id"", ""Name"", ""Description"", ""Category"", ""PricePerPiece"", ""Emoji"", ""IsActive"", ""SortOrder"", ""CreatedAt"", ""UpdatedAt"")
                VALUES ('{id}', '{name.Replace("'", "''")}', '{description.Replace("'", "''")}', '{category}', {price.ToString(CultureInfo.InvariantCulture)}, '{emoji}', true, {sortOrder}, NOW(), NOW())
                ON CONFLICT (""Id"") DO UPDATE SET
                  ""Name"" = EXCLUDED.""Name"",
                  ""Description"" = EXCLUDED.""Description"",
                  ""Category"" = EXCLUDED.""Category"",
                  ""PricePerPiece"" = EXCLUDED.""PricePerPiece"",
                  ""Emoji"" = EXCLUDED.""Emoji"",
                  ""IsActive"" = true,
                  ""SortOrder"" = EXCLUDED.""SortOrder"",
                  ""UpdatedAt"" = NOW();
            ");
        }

        // Short name on purpose — used many times in Up().
        private static void G(MigrationBuilder mb, string id, string serviceId,
            string name, decimal price, int sortOrder)
        {
            mb.Sql($@"
                INSERT INTO ""GarmentTypes"" (""Id"", ""ServiceId"", ""Name"", ""PriceOverride"", ""SortOrder"", ""CreatedAt"", ""UpdatedAt"")
                VALUES ('{id}', '{serviceId}', '{name.Replace("'", "''")}', {price.ToString(CultureInfo.InvariantCulture)}, {sortOrder}, NOW(), NOW())
                ON CONFLICT (""Id"") DO UPDATE SET
                  ""ServiceId"" = EXCLUDED.""ServiceId"",
                  ""Name"" = EXCLUDED.""Name"",
                  ""PriceOverride"" = EXCLUDED.""PriceOverride"",
                  ""SortOrder"" = EXCLUDED.""SortOrder"",
                  ""UpdatedAt"" = NOW();
            ");
        }
    }
}
