using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddUrgentPickup : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "IsUrgent",
                table: "Orders",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<decimal>(
                name: "UrgentFee",
                table: "Orders",
                type: "numeric",
                nullable: false,
                defaultValue: 0m);

            // Seed the admin-editable urgent-pickup settings (Settings page).
            // Enabled by default so the ASAP option works once deployed; fee is
            // ₹0 (free) until the operator decides to charge; operating hours
            // gate when the customer app shows the ASAP card (24h local, hours).
            var seededAt = new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc);
            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[,]
                {
                    { new Guid("a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e01"), "Enable urgent / ASAP pickup (the customer-facing 'As soon as possible' option). true/false.", true, "urgent_pickup_enabled", seededAt, "true", "bool" },
                    { new Guid("a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e02"), "Flat fee (₹) added for an urgent pickup. 0 = free.", true, "urgent_pickup_fee", seededAt, "0", "decimal" },
                    { new Guid("a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e03"), "Hour (0-23, local) from which the ASAP option is shown in the app.", true, "urgent_hours_open", seededAt, "8", "int" },
                    { new Guid("a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e04"), "Hour (0-23, local) after which the ASAP option is hidden in the app.", true, "urgent_hours_close", seededAt, "21", "int" },
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "IsUrgent",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "UrgentFee",
                table: "Orders");

            foreach (var id in new[]
            {
                "a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e01",
                "a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e02",
                "a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e03",
                "a1c2e3f4-5b6a-4c7d-8e9f-1a2b3c4d5e04",
            })
            {
                migrationBuilder.DeleteData(
                    table: "AppConfigs", keyColumn: "Id", keyValue: new Guid(id));
            }
        }
    }
}
