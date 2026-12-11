using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddReferralAdminCheck : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTime>(
                name: "AwaitingCheckSince",
                table: "Referrals",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "CheckedAt",
                table: "Referrals",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "CheckedByUserId",
                table: "Referrals",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "FirstOrderId",
                table: "Referrals",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "RejectionReason",
                table: "Referrals",
                type: "character varying(300)",
                maxLength: 300,
                nullable: true);

            migrationBuilder.InsertData(
                table: "AppConfigs",
                columns: new[] { "Id", "Description", "IsActive", "Key", "UpdatedAt", "Value", "ValueType" },
                values: new object[] { new Guid("f8f7570b-d77c-b5d3-bd0d-29f40a480978"), "Check the friend's mobile number in admin before paying the referral reward", true, "referral_requires_review", new DateTime(2026, 1, 1, 0, 0, 0, 0, DateTimeKind.Utc), "true", "bool" });

            migrationBuilder.CreateIndex(
                name: "IX_Referrals_Status",
                table: "Referrals",
                column: "Status");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_Referrals_Status",
                table: "Referrals");

            migrationBuilder.DeleteData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("f8f7570b-d77c-b5d3-bd0d-29f40a480978"));

            migrationBuilder.DropColumn(
                name: "AwaitingCheckSince",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "CheckedAt",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "CheckedByUserId",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "FirstOrderId",
                table: "Referrals");

            migrationBuilder.DropColumn(
                name: "RejectionReason",
                table: "Referrals");
        }
    }
}
