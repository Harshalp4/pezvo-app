using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class OrderAlarmAndTestOrders : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "IsTestCustomer",
                table: "Users",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<DateTime>(
                name: "AlarmChangedAt",
                table: "Orders",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AlarmChangedBy",
                table: "Orders",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "AlarmMode",
                table: "Orders",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<string>(
                name: "AlarmReason",
                table: "Orders",
                type: "character varying(200)",
                maxLength: 200,
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "IsTest",
                table: "Orders",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateIndex(
                name: "IX_Orders_IsTest",
                table: "Orders",
                column: "IsTest",
                filter: "\"IsTest\"");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_Orders_IsTest",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "IsTestCustomer",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "AlarmChangedAt",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "AlarmChangedBy",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "AlarmMode",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "AlarmReason",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "IsTest",
                table: "Orders");
        }
    }
}
