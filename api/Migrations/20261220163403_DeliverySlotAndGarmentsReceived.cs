using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class DeliverySlotAndGarmentsReceived : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateOnly>(
                name: "DeliveryDate",
                table: "Orders",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "DeliverySlotId",
                table: "Orders",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "GarmentsReceivedNotifiedAt",
                table: "Orders",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_Orders_DeliveryDate_DeliverySlotId",
                table: "Orders",
                columns: new[] { "DeliveryDate", "DeliverySlotId" });

            migrationBuilder.CreateIndex(
                name: "IX_Orders_DeliverySlotId",
                table: "Orders",
                column: "DeliverySlotId");

            migrationBuilder.AddForeignKey(
                name: "FK_Orders_PickupSlots_DeliverySlotId",
                table: "Orders",
                column: "DeliverySlotId",
                principalTable: "PickupSlots",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_Orders_PickupSlots_DeliverySlotId",
                table: "Orders");

            migrationBuilder.DropIndex(
                name: "IX_Orders_DeliveryDate_DeliverySlotId",
                table: "Orders");

            migrationBuilder.DropIndex(
                name: "IX_Orders_DeliverySlotId",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "DeliveryDate",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "DeliverySlotId",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "GarmentsReceivedNotifiedAt",
                table: "Orders");
        }
    }
}
