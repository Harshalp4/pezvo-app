using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Pezvo.API.Migrations
{
    /// <inheritdoc />
    public partial class AddIsActiveToAppConfig : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "IsActive",
                table: "AppConfigs",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("05e5b57e-2b2e-7046-06ec-a1c40dd89a0c"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0add4e96-45fd-2d80-284f-d12f0806e39e"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0bd89859-298d-d8cf-12bd-a6e4bc9d6461"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("0cb65619-72d7-fd58-d2ab-e899c53f268b"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("149e6edd-6591-e537-f107-00f075b255df"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("1898b9f7-1e0a-3320-e34d-99f48c6dce1e"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("21b39839-b554-1609-c576-b0b8c4ec891f"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2258b1af-4152-7093-cc32-e9a41c15ea73"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("23beb063-82c2-a30f-edb0-9c46d45cc144"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("24b81d69-d74a-7550-3a18-c1c7120d5e1f"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2a62f054-66d0-479d-677a-41706a3d31ff"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("2f9b6840-b0ac-d529-41e7-56b1c33bca2a"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("412aa49c-816c-a430-9e8a-9afad61dca2e"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("432f5030-e44a-3381-ed39-0e1b8906193f"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("435ef86f-cc40-1172-786b-425d921f8611"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("4663a7b0-253c-1bcc-c7c4-3a7aa1f6ae54"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("47202eb2-6a83-a777-7e1c-18bd6477dedd"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("4fb026df-6b74-8785-9f05-dad45e7848de"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("5f61f22b-14a0-215d-b996-4efdb578f52b"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("6ad2d067-73b6-27be-9de3-28ecba0ce476"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("78e6f762-e263-4074-0f7f-d40f31fa4ca9"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("981f3ec9-cae7-dc71-e33f-64cca00bcbc6"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9af0ff6f-ff57-96a6-1d51-d0774d9ac4f5"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("9da38cd9-64f1-9337-c9e7-2911664190e1"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("a0598e27-3a8b-c112-d1b1-e4ccc1958a04"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("a60892bf-a210-baaf-8503-9d332340da2f"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("ae2dd819-9544-6ac6-dbdc-dae69f5680e8"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("b5c00850-9420-4703-41b6-35ed29227ddd"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("c32d4a25-374a-faad-75f7-0655f69b8788"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("c5d596b9-1fb5-c13f-5720-e1e91aad4322"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("cb828d04-e578-664e-5c25-d13cc019fb88"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("d9d04f69-8bc7-1638-5822-4ffc7432aab2"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("db4fe817-d836-5bd5-e46b-9779ef2fb9ba"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("e7fb8ebc-8b3f-8733-84cb-6bff62afcb80"),
                column: "IsActive",
                value: true);

            migrationBuilder.UpdateData(
                table: "AppConfigs",
                keyColumn: "Id",
                keyValue: new Guid("fd0027de-2f32-afcb-f409-cdffabda3de8"),
                column: "IsActive",
                value: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "IsActive",
                table: "AppConfigs");
        }
    }
}
