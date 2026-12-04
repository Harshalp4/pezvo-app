using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <summary>
    /// Replaces the existing catalog with the Aquawash rate card.
    /// Two services (Dry Clean, Steam Press) with detailed garment-type
    /// pricing. Multi-priced items (Blazer Normal/Heavy, Saree variants,
    /// Soft Toy sizes, etc.) are flattened into separate garment types so
    /// the rider/facility "Add items" flow can pick the exact variant
    /// without dialog complexity. Old services are soft-deleted (IsActive=false)
    /// so existing OrderItem rows keep their FK references intact.
    /// </summary>
    public partial class AddAquawashCatalog : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Soft-delete every existing service so the customer catalog only
            // shows the new Aquawash list. Past orders keep their references.
            migrationBuilder.Sql(@"UPDATE ""Services"" SET ""IsActive"" = false;");

            // --- DRY CLEAN ---------------------------------------------------
            const string dryCleanId = "40000000-0000-0000-0000-000000000001";
            migrationBuilder.Sql($@"
                INSERT INTO ""Services"" (""Id"", ""Name"", ""Description"", ""Category"", ""PricePerPiece"", ""Emoji"", ""IsActive"", ""SortOrder"", ""CreatedAt"", ""UpdatedAt"")
                VALUES ('{dryCleanId}', 'Dry Clean', 'Premium solvent-based cleaning for delicate fabrics', 'clothes', 79, '✨', true, 1, NOW(), NOW())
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

            // --- STEAM PRESS ------------------------------------------------
            const string steamPressId = "40000000-0000-0000-0000-000000000002";
            migrationBuilder.Sql($@"
                INSERT INTO ""Services"" (""Id"", ""Name"", ""Description"", ""Category"", ""PricePerPiece"", ""Emoji"", ""IsActive"", ""SortOrder"", ""CreatedAt"", ""UpdatedAt"")
                VALUES ('{steamPressId}', 'Steam Press', 'Light ironing / steam press, no wash', 'clothes', 19, '♨️', true, 2, NOW(), NOW())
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

            // --- GARMENT TYPES -----------------------------------------------
            // Stable GUIDs: 50000000-XX-YY where XX = service number, YY = item sort order.
            void InsertGarment(string id, string serviceId, string name, decimal price, int sort)
            {
                migrationBuilder.Sql($@"
                    INSERT INTO ""GarmentTypes"" (""Id"", ""ServiceId"", ""Name"", ""PriceOverride"", ""SortOrder"", ""CreatedAt"", ""UpdatedAt"")
                    VALUES ('{id}', '{serviceId}', '{name.Replace("'", "''")}', {price.ToString(System.Globalization.CultureInfo.InvariantCulture)}, {sort}, NOW(), NOW())
                    ON CONFLICT (""Id"") DO UPDATE SET
                      ""ServiceId"" = EXCLUDED.""ServiceId"",
                      ""Name"" = EXCLUDED.""Name"",
                      ""PriceOverride"" = EXCLUDED.""PriceOverride"",
                      ""SortOrder"" = EXCLUDED.""SortOrder"",
                      ""UpdatedAt"" = NOW();
                ");
            }

            // Dry Clean items (50000000-0001-XXXX)
            InsertGarment("50000000-0000-0000-0001-000000000001", dryCleanId, "Shirt", 79m, 1);
            InsertGarment("50000000-0000-0000-0001-000000000002", dryCleanId, "Pant", 79m, 2);
            InsertGarment("50000000-0000-0000-0001-000000000003", dryCleanId, "Jeans", 99m, 3);
            InsertGarment("50000000-0000-0000-0001-000000000004", dryCleanId, "Blazer (Normal)", 229m, 4);
            InsertGarment("50000000-0000-0000-0001-000000000005", dryCleanId, "Blazer (Heavy)", 259m, 5);
            InsertGarment("50000000-0000-0000-0001-000000000006", dryCleanId, "Saree (Normal)", 169m, 6);
            InsertGarment("50000000-0000-0000-0001-000000000007", dryCleanId, "Saree (Heavy)", 209m, 7);
            InsertGarment("50000000-0000-0000-0001-000000000008", dryCleanId, "Saree (Diamond)", 249m, 8);
            InsertGarment("50000000-0000-0000-0001-000000000009", dryCleanId, "Saree (Navvari)", 199m, 9);
            InsertGarment("50000000-0000-0000-0001-00000000000a", dryCleanId, "Blouse / Top", 49m, 10);
            InsertGarment("50000000-0000-0000-0001-00000000000b", dryCleanId, "Lehenga/Gown/Anarkali (Normal)", 309m, 11);
            InsertGarment("50000000-0000-0000-0001-00000000000c", dryCleanId, "Lehenga/Gown/Anarkali (Heavy)", 509m, 12);
            InsertGarment("50000000-0000-0000-0001-00000000000d", dryCleanId, "Sherwani", 309m, 13);
            InsertGarment("50000000-0000-0000-0001-00000000000e", dryCleanId, "Blanket (Single)", 259m, 14);
            InsertGarment("50000000-0000-0000-0001-00000000000f", dryCleanId, "Blanket (Double)", 309m, 15);
            InsertGarment("50000000-0000-0000-0001-000000000010", dryCleanId, "Bedsheet (Single)", 159m, 16);
            InsertGarment("50000000-0000-0000-0001-000000000011", dryCleanId, "Bedsheet (Double)", 259m, 17);
            InsertGarment("50000000-0000-0000-0001-000000000012", dryCleanId, "Curtain", 49m, 18);
            InsertGarment("50000000-0000-0000-0001-000000000013", dryCleanId, "Pillow Cover", 49m, 19);
            InsertGarment("50000000-0000-0000-0001-000000000014", dryCleanId, "Carpet (per sqft)", 49m, 20);
            InsertGarment("50000000-0000-0000-0001-000000000015", dryCleanId, "Leather Jacket", 399m, 21);
            InsertGarment("50000000-0000-0000-0001-000000000016", dryCleanId, "Shoes Wash", 249m, 22);
            InsertGarment("50000000-0000-0000-0001-000000000017", dryCleanId, "Soft Toy (Small)", 49m, 23);
            InsertGarment("50000000-0000-0000-0001-000000000018", dryCleanId, "Soft Toy (Medium)", 99m, 24);
            InsertGarment("50000000-0000-0000-0001-000000000019", dryCleanId, "Soft Toy (Large)", 149m, 25);
            InsertGarment("50000000-0000-0000-0001-00000000001a", dryCleanId, "Tie", 59m, 26);
            InsertGarment("50000000-0000-0000-0001-00000000001b", dryCleanId, "Sofa Cover (per seat)", 99m, 27);

            // Steam Press items (50000000-0002-XXXX)
            InsertGarment("50000000-0000-0000-0002-000000000001", steamPressId, "Shirt", 19m, 1);
            InsertGarment("50000000-0000-0000-0002-000000000002", steamPressId, "Pant", 19m, 2);
            InsertGarment("50000000-0000-0000-0002-000000000003", steamPressId, "Jeans", 29m, 3);
            InsertGarment("50000000-0000-0000-0002-000000000004", steamPressId, "Blazer", 69m, 4);
            InsertGarment("50000000-0000-0000-0002-000000000005", steamPressId, "Saree (Normal)", 59m, 5);
            InsertGarment("50000000-0000-0000-0002-000000000006", steamPressId, "Saree (Heavy)", 79m, 6);
            InsertGarment("50000000-0000-0000-0002-000000000007", steamPressId, "Saree (Diamond)", 109m, 7);
            InsertGarment("50000000-0000-0000-0002-000000000008", steamPressId, "Saree (Navvari)", 109m, 8);
            InsertGarment("50000000-0000-0000-0002-000000000009", steamPressId, "Blouse / Top", 19m, 9);
            InsertGarment("50000000-0000-0000-0002-00000000000a", steamPressId, "Kids Cloth (Below 12)", 19m, 10);
            InsertGarment("50000000-0000-0000-0002-00000000000b", steamPressId, "Saree (Roll Press)", 109m, 11);
            InsertGarment("50000000-0000-0000-0002-00000000000c", steamPressId, "Lehenga/Gown/Anarkali", 149m, 12);
            InsertGarment("50000000-0000-0000-0002-00000000000d", steamPressId, "Sherwani", 200m, 13);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            // Reactivate the previous catalog and drop the Aquawash inserts.
            migrationBuilder.Sql(@"
                DELETE FROM ""GarmentTypes"" WHERE ""ServiceId"" IN (
                    '40000000-0000-0000-0001-000000000001'::uuid,
                    '40000000-0000-0000-0000-000000000001'::uuid,
                    '40000000-0000-0000-0000-000000000002'::uuid
                );
                DELETE FROM ""Services"" WHERE ""Id"" IN (
                    '40000000-0000-0000-0000-000000000001'::uuid,
                    '40000000-0000-0000-0000-000000000002'::uuid
                );
                UPDATE ""Services"" SET ""IsActive"" = true;
            ");
        }
    }
}
