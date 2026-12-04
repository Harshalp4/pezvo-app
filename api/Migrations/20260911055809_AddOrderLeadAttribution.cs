using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddOrderLeadAttribution : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "AttributionOperatorId",
                table: "Orders",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "CampaignUtm",
                table: "Orders",
                type: "character varying(2000)",
                maxLength: 2000,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "LeadId",
                table: "Orders",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "LeadSource",
                table: "Orders",
                type: "character varying(200)",
                maxLength: 200,
                nullable: true);

            migrationBuilder.CreateIndex(
                name: "IX_Orders_LeadId",
                table: "Orders",
                column: "LeadId");

            migrationBuilder.AddForeignKey(
                name: "FK_Orders_Leads_LeadId",
                table: "Orders",
                column: "LeadId",
                principalTable: "Leads",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_Orders_Leads_LeadId",
                table: "Orders");

            migrationBuilder.DropIndex(
                name: "IX_Orders_LeadId",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "AttributionOperatorId",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "CampaignUtm",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "LeadId",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "LeadSource",
                table: "Orders");
        }
    }
}
