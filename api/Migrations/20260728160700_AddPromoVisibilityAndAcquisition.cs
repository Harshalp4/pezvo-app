using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddPromoVisibilityAndAcquisition : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTime>(
                name: "AcquisitionAt",
                table: "Users",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AcquisitionSourceCode",
                table: "Users",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AcquisitionSourceName",
                table: "Users",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "IsHidden",
                table: "PromoCodes",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<bool>(
                name: "NewCustomersOnly",
                table: "PromoCodes",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<string>(
                name: "SourceName",
                table: "PromoCodes",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SourceType",
                table: "PromoCodes",
                type: "text",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "AcquisitionAt",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "AcquisitionSourceCode",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "AcquisitionSourceName",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "IsHidden",
                table: "PromoCodes");

            migrationBuilder.DropColumn(
                name: "NewCustomersOnly",
                table: "PromoCodes");

            migrationBuilder.DropColumn(
                name: "SourceName",
                table: "PromoCodes");

            migrationBuilder.DropColumn(
                name: "SourceType",
                table: "PromoCodes");
        }
    }
}
