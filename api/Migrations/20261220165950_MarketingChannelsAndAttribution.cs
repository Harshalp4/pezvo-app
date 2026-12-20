using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class MarketingChannelsAndAttribution : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "AttributedChannelId",
                table: "Users",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "AttributionMethod",
                table: "Users",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "HeardFrom",
                table: "Users",
                type: "character varying(60)",
                maxLength: 60,
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "HeardFromAskedAt",
                table: "Users",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "HeardFromChannelId",
                table: "Users",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "HeardFromDetail",
                table: "Users",
                type: "character varying(100)",
                maxLength: 100,
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "InstallAt",
                table: "Users",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "InstallChannelId",
                table: "Users",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "InstallMatch",
                table: "Users",
                type: "character varying(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "InstallReferrerRaw",
                table: "Users",
                type: "character varying(500)",
                maxLength: 500,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "InstallUtmCampaign",
                table: "Users",
                type: "character varying(120)",
                maxLength: 120,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "InstallUtmMedium",
                table: "Users",
                type: "character varying(120)",
                maxLength: 120,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "InstallUtmSource",
                table: "Users",
                type: "character varying(120)",
                maxLength: 120,
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "MarketingChannelId",
                table: "PromoCodes",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "MarketingChannels",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Slug = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: false),
                    Name = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    Type = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    SalespersonName = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: true),
                    Note = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    IsActive = table.Column<bool>(type: "boolean", nullable: false),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_MarketingChannels", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "MarketingClicks",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ChannelId = table.Column<Guid>(type: "uuid", nullable: false),
                    At = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    Platform = table.Column<string>(type: "character varying(10)", maxLength: 10, nullable: false),
                    IpHash = table.Column<string>(type: "character varying(64)", maxLength: 64, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_MarketingClicks", x => x.Id);
                    table.ForeignKey(
                        name: "FK_MarketingClicks_MarketingChannels_ChannelId",
                        column: x => x.ChannelId,
                        principalTable: "MarketingChannels",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateTable(
                name: "MarketingSpends",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    ChannelId = table.Column<Guid>(type: "uuid", nullable: false),
                    Month = table.Column<DateOnly>(type: "date", nullable: false),
                    Amount = table.Column<decimal>(type: "numeric(12,2)", precision: 12, scale: 2, nullable: false),
                    Note = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: true),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_MarketingSpends", x => x.Id);
                    table.ForeignKey(
                        name: "FK_MarketingSpends_MarketingChannels_ChannelId",
                        column: x => x.ChannelId,
                        principalTable: "MarketingChannels",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_Users_AttributedChannelId",
                table: "Users",
                column: "AttributedChannelId");

            migrationBuilder.CreateIndex(
                name: "IX_MarketingChannels_Slug",
                table: "MarketingChannels",
                column: "Slug",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_MarketingClicks_ChannelId_At",
                table: "MarketingClicks",
                columns: new[] { "ChannelId", "At" });

            migrationBuilder.CreateIndex(
                name: "IX_MarketingClicks_Platform_At",
                table: "MarketingClicks",
                columns: new[] { "Platform", "At" });

            migrationBuilder.CreateIndex(
                name: "IX_MarketingSpends_ChannelId_Month",
                table: "MarketingSpends",
                columns: new[] { "ChannelId", "Month" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "MarketingClicks");

            migrationBuilder.DropTable(
                name: "MarketingSpends");

            migrationBuilder.DropTable(
                name: "MarketingChannels");

            migrationBuilder.DropIndex(
                name: "IX_Users_AttributedChannelId",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "AttributedChannelId",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "AttributionMethod",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "HeardFrom",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "HeardFromAskedAt",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "HeardFromChannelId",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "HeardFromDetail",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallAt",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallChannelId",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallMatch",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallReferrerRaw",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallUtmCampaign",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallUtmMedium",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "InstallUtmSource",
                table: "Users");

            migrationBuilder.DropColumn(
                name: "MarketingChannelId",
                table: "PromoCodes");
        }
    }
}
