using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class GarmentMissingAndPickupNoAccept : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTime>(
                name: "PickupNoAcceptAlertedAt",
                table: "Orders",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "FoundAt",
                table: "GarmentPieces",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "FoundBy",
                table: "GarmentPieces",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "HandedOverManualReason",
                table: "GarmentPieces",
                type: "character varying(200)",
                maxLength: 200,
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "HandedOverManually",
                table: "GarmentPieces",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<DateTime>(
                name: "LostConfirmedAt",
                table: "GarmentPieces",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "LostConfirmedBy",
                table: "GarmentPieces",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "LostResolution",
                table: "GarmentPieces",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "MissingAt",
                table: "GarmentPieces",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "MissingBy",
                table: "GarmentPieces",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "MissingNote",
                table: "GarmentPieces",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "MissingPhotoUrl",
                table: "GarmentPieces",
                type: "character varying(1000)",
                maxLength: 1000,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "MissingReason",
                table: "GarmentPieces",
                type: "character varying(30)",
                maxLength: 30,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "PackedManualReason",
                table: "GarmentPieces",
                type: "character varying(200)",
                maxLength: 200,
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "PackedManually",
                table: "GarmentPieces",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<bool>(
                name: "ReturnPending",
                table: "GarmentPieces",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateIndex(
                name: "IX_GarmentPieces_MissingAt",
                table: "GarmentPieces",
                column: "MissingAt",
                filter: "\"MissingAt\" IS NOT NULL");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_GarmentPieces_MissingAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "PickupNoAcceptAlertedAt",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "FoundAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "FoundBy",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "HandedOverManualReason",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "HandedOverManually",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "LostConfirmedAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "LostConfirmedBy",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "LostResolution",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "MissingAt",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "MissingBy",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "MissingNote",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "MissingPhotoUrl",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "MissingReason",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "PackedManualReason",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "PackedManually",
                table: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "ReturnPending",
                table: "GarmentPieces");
        }
    }
}
