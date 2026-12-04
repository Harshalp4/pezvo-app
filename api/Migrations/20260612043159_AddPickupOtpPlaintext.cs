using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddPickupOtpPlaintext : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "PickupOtp",
                table: "Orders",
                type: "character varying(8)",
                maxLength: 8,
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "PickupOtp",
                table: "Orders");
        }
    }
}
