using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddActiveAssignmentUniqueIndex : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Defensive cleanup: the duplicate-offer race this index fixes may
            // already have produced multiple "active" assignments for the same
            // (OrderId, Type). Demote all but one per group before creating the
            // unique index, otherwise CREATE UNIQUE INDEX would fail. We keep
            // the most-advanced row (InProgress > Accepted > InTransitToFacility
            // > Offered, oldest first as tie-break); losers that were merely
            // Offered become Expired (6), anything further along becomes
            // Cancelled (4). Status ints: Accepted=1, InProgress=2, Offered=5,
            // InTransitToFacility=8.
            migrationBuilder.Sql("""
                WITH ranked AS (
                    SELECT "Id",
                           "Status",
                           ROW_NUMBER() OVER (
                               PARTITION BY "OrderId", "Type"
                               ORDER BY CASE "Status"
                                            WHEN 2 THEN 0
                                            WHEN 1 THEN 1
                                            WHEN 8 THEN 2
                                            WHEN 5 THEN 3
                                        END,
                                        "CreatedAt"
                           ) AS rn
                    FROM "OrderAssignments"
                    WHERE "Status" IN (1, 2, 5, 8)
                )
                UPDATE "OrderAssignments" oa
                SET "Status" = CASE WHEN oa."Status" = 5 THEN 6 ELSE 4 END,
                    "UpdatedAt" = NOW() AT TIME ZONE 'UTC'
                FROM ranked r
                WHERE oa."Id" = r."Id" AND r.rn > 1;
                """);

            migrationBuilder.CreateIndex(
                name: "IX_OrderAssignments_OrderId_Type_ActiveUnique",
                table: "OrderAssignments",
                columns: new[] { "OrderId", "Type" },
                unique: true,
                filter: "\"Status\" IN (1, 2, 5, 8)");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_OrderAssignments_OrderId_Type_ActiveUnique",
                table: "OrderAssignments");
        }
    }
}
