using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddGenderAndDateOfBirthToUser : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            // Gender/DateOfBirth already exist (added by the earlier, now-deleted
            // migration 20260429180655_AddGenderAndDobToUser) as text / timestamptz.
            // Re-adding them would fail, so instead align their types to the
            // current model (varchar(20) / date). The columns are empty, so the
            // casts are safe.
            // Fresh databases (e.g. a new brand deployment) never ran the deleted
            // migration, so create the columns first when they are missing.
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ADD COLUMN IF NOT EXISTS ""DateOfBirth"" timestamp with time zone NULL;");
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ADD COLUMN IF NOT EXISTS ""Gender"" text NULL;");
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ALTER COLUMN ""DateOfBirth"" TYPE date USING ""DateOfBirth""::date;");
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ALTER COLUMN ""Gender"" TYPE character varying(20);");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ALTER COLUMN ""DateOfBirth"" TYPE timestamp with time zone USING ""DateOfBirth""::timestamp with time zone;");
            migrationBuilder.Sql(@"ALTER TABLE ""Users"" ALTER COLUMN ""Gender"" TYPE text;");
        }
    }
}
