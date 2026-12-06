using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddOfferRibbons : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "OfferRibbons",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Text = table.Column<string>(type: "character varying(90)", maxLength: 90, nullable: false),
                    PromoCodeId = table.Column<Guid>(type: "uuid", nullable: true),
                    ActionType = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false, defaultValue: "apply_code"),
                    ActionValue = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    Style = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false, defaultValue: "gold"),
                    HomeStyle = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false, defaultValue: "ribbon"),
                    TicketTitle = table.Column<string>(type: "character varying(30)", maxLength: 30, nullable: true),
                    TicketSubtitle = table.Column<string>(type: "character varying(70)", maxLength: 70, nullable: true),
                    Screens = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: false),
                    ShowSideTab = table.Column<bool>(type: "boolean", nullable: false),
                    CornerLabel = table.Column<string>(type: "character varying(14)", maxLength: 14, nullable: true),
                    CornerServiceIds = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    CornerOnBookCard = table.Column<bool>(type: "boolean", nullable: false),
                    CornerOnRewardsCard = table.Column<bool>(type: "boolean", nullable: false),
                    Audience = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false, defaultValue: "everyone"),
                    StartsAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    EndsAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ShowCountdown = table.Column<bool>(type: "boolean", nullable: false),
                    Dismissible = table.Column<bool>(type: "boolean", nullable: false),
                    DisplayOrder = table.Column<int>(type: "integer", nullable: false),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    CreatedByAdminId = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedByAdminId = table.Column<Guid>(type: "uuid", nullable: true),
                    AuditLog = table.Column<string>(type: "character varying(8000)", maxLength: 8000, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_OfferRibbons", x => x.Id);
                    table.ForeignKey(
                        name: "FK_OfferRibbons_PromoCodes_PromoCodeId",
                        column: x => x.PromoCodeId,
                        principalTable: "PromoCodes",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.SetNull);
                });

            migrationBuilder.CreateIndex(
                name: "IX_OfferRibbons_IsActive_DisplayOrder",
                table: "OfferRibbons",
                columns: new[] { "IsActive", "DisplayOrder" });

            migrationBuilder.CreateIndex(
                name: "IX_OfferRibbons_PromoCodeId",
                table: "OfferRibbons",
                column: "PromoCodeId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "OfferRibbons");
        }
    }
}
