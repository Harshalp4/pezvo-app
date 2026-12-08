using System;
using System.Collections.Generic;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddGarmentTracking : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<DateTime>(
                name: "GarmentCountCheckedAt",
                table: "Orders",
                type: "timestamp with time zone",
                nullable: true);

            migrationBuilder.AddColumn<Guid>(
                name: "GarmentCountCheckedBy",
                table: "Orders",
                type: "uuid",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "GarmentTrackingEnabled",
                table: "Orders",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.CreateTable(
                name: "GarmentPieces",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    OrderId = table.Column<Guid>(type: "uuid", nullable: false),
                    OrderItemId = table.Column<Guid>(type: "uuid", nullable: true),
                    ParentPieceId = table.Column<Guid>(type: "uuid", nullable: true),
                    Seq = table.Column<int>(type: "integer", nullable: false),
                    PieceCode = table.Column<string>(type: "character varying(16)", maxLength: 16, nullable: false),
                    ServiceName = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: false),
                    GarmentTypeName = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: true),
                    Route = table.Column<int>(type: "integer", nullable: false),
                    Description = table.Column<string>(type: "character varying(120)", maxLength: 120, nullable: true),
                    ComponentLabel = table.Column<string>(type: "character varying(60)", maxLength: 60, nullable: true),
                    Colour = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    CareNotes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    ConditionNotes = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    IntakePhotoUrls = table.Column<List<string>>(type: "text[]", nullable: false),
                    Stage = table.Column<int>(type: "integer", nullable: false),
                    Location = table.Column<string>(type: "character varying(80)", maxLength: 80, nullable: true),
                    IsOnHold = table.Column<bool>(type: "boolean", nullable: false),
                    HoldReason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    ReworkCount = table.Column<int>(type: "integer", nullable: false),
                    TagStatus = table.Column<int>(type: "integer", nullable: false),
                    PrintCount = table.Column<int>(type: "integer", nullable: false),
                    TagVerifiedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    TagVerifiedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    ReleasedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    VoidReason = table.Column<string>(type: "character varying(300)", maxLength: 300, nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    UpdatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    LastEventAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    LastActorId = table.Column<Guid>(type: "uuid", nullable: true),
                    xmin = table.Column<uint>(type: "xid", rowVersion: true, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_GarmentPieces", x => x.Id);
                    table.ForeignKey(
                        name: "FK_GarmentPieces_GarmentPieces_ParentPieceId",
                        column: x => x.ParentPieceId,
                        principalTable: "GarmentPieces",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_GarmentPieces_OrderItems_OrderItemId",
                        column: x => x.OrderItemId,
                        principalTable: "OrderItems",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "FK_GarmentPieces_Orders_OrderId",
                        column: x => x.OrderId,
                        principalTable: "Orders",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "IntakeDiscrepancies",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    OrderId = table.Column<Guid>(type: "uuid", nullable: false),
                    OrderItemId = table.Column<Guid>(type: "uuid", nullable: true),
                    ItemLabel = table.Column<string>(type: "character varying(200)", maxLength: 200, nullable: false),
                    Booked = table.Column<int>(type: "integer", nullable: false),
                    Received = table.Column<int>(type: "integer", nullable: false),
                    Note = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    IsResolved = table.Column<bool>(type: "boolean", nullable: false),
                    Resolution = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: true),
                    ResolutionNote = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    CreatedBy = table.Column<Guid>(type: "uuid", nullable: true),
                    ResolvedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    ResolvedBy = table.Column<Guid>(type: "uuid", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_IntakeDiscrepancies", x => x.Id);
                    table.ForeignKey(
                        name: "FK_IntakeDiscrepancies_OrderItems_OrderItemId",
                        column: x => x.OrderItemId,
                        principalTable: "OrderItems",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.SetNull);
                    table.ForeignKey(
                        name: "FK_IntakeDiscrepancies_Orders_OrderId",
                        column: x => x.OrderId,
                        principalTable: "Orders",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateTable(
                name: "PieceEvents",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    PieceId = table.Column<Guid>(type: "uuid", nullable: false),
                    OrderId = table.Column<Guid>(type: "uuid", nullable: false),
                    Type = table.Column<string>(type: "character varying(40)", maxLength: 40, nullable: false),
                    FromStage = table.Column<int>(type: "integer", nullable: true),
                    ToStage = table.Column<int>(type: "integer", nullable: true),
                    ActorUserId = table.Column<Guid>(type: "uuid", nullable: true),
                    Station = table.Column<string>(type: "character varying(80)", maxLength: 80, nullable: true),
                    Location = table.Column<string>(type: "character varying(80)", maxLength: 80, nullable: true),
                    CreatedAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: false),
                    ClientAt = table.Column<DateTime>(type: "timestamp with time zone", nullable: true),
                    Reason = table.Column<string>(type: "character varying(500)", maxLength: 500, nullable: true),
                    Details = table.Column<string>(type: "character varying(2000)", maxLength: 2000, nullable: true),
                    EvidenceUrl = table.Column<string>(type: "character varying(1000)", maxLength: 1000, nullable: true),
                    IdempotencyKey = table.Column<string>(type: "character varying(100)", maxLength: 100, nullable: true),
                    ReworkCycle = table.Column<int>(type: "integer", nullable: true),
                    BatchId = table.Column<Guid>(type: "uuid", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_PieceEvents", x => x.Id);
                    table.ForeignKey(
                        name: "FK_PieceEvents_GarmentPieces_PieceId",
                        column: x => x.PieceId,
                        principalTable: "GarmentPieces",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_GarmentPieces_Line_Seq",
                table: "GarmentPieces",
                columns: new[] { "OrderItemId", "Seq" },
                unique: true,
                filter: "\"ParentPieceId\" IS NULL AND \"OrderItemId\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_GarmentPieces_OrderId",
                table: "GarmentPieces",
                column: "OrderId");

            migrationBuilder.CreateIndex(
                name: "IX_GarmentPieces_Parent_Seq",
                table: "GarmentPieces",
                columns: new[] { "ParentPieceId", "Seq" },
                unique: true,
                filter: "\"ParentPieceId\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_GarmentPieces_PieceCode",
                table: "GarmentPieces",
                column: "PieceCode",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_IntakeDiscrepancies_OrderId_IsResolved",
                table: "IntakeDiscrepancies",
                columns: new[] { "OrderId", "IsResolved" });

            migrationBuilder.CreateIndex(
                name: "IX_IntakeDiscrepancies_OrderItemId",
                table: "IntakeDiscrepancies",
                column: "OrderItemId");

            migrationBuilder.CreateIndex(
                name: "IX_PieceEvents_IdempotencyKey",
                table: "PieceEvents",
                column: "IdempotencyKey",
                unique: true,
                filter: "\"IdempotencyKey\" IS NOT NULL");

            migrationBuilder.CreateIndex(
                name: "IX_PieceEvents_OrderId",
                table: "PieceEvents",
                column: "OrderId");

            migrationBuilder.CreateIndex(
                name: "IX_PieceEvents_PieceId_CreatedAt",
                table: "PieceEvents",
                columns: new[] { "PieceId", "CreatedAt" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "IntakeDiscrepancies");

            migrationBuilder.DropTable(
                name: "PieceEvents");

            migrationBuilder.DropTable(
                name: "GarmentPieces");

            migrationBuilder.DropColumn(
                name: "GarmentCountCheckedAt",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "GarmentCountCheckedBy",
                table: "Orders");

            migrationBuilder.DropColumn(
                name: "GarmentTrackingEnabled",
                table: "Orders");
        }
    }
}
