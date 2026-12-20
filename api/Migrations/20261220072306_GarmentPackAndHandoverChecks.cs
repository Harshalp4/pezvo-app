using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class GarmentPackAndHandoverChecks : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTime>(
                name: "HandedOverAt",
                table: "GarmentPieces",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "HandedOverBy",
                table: "GarmentPieces",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "PackedAt",
                table: "GarmentPieces",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "PackedBy",
                table: "GarmentPieces",
                type: "uuid",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "HandedOverAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "HandedOverBy",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "PackedAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "PackedBy",
                table: "GarmentPieces");
        }
    }
}
