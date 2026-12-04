namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using System.Text;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Services;

/// <summary>
/// Historical order entry for records that pre-date the app: a single form
/// order, or a CSV/Excel sheet parsed on the server. Requires orders.create.
/// </summary>
public static class AdminOrderImportEndpoints
{
    public static RouteGroupBuilder MapAdminOrderImportEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/orders")
            .WithTags("Admin Order Import")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce);

        // Sample file with the exact column names and real catalogue spellings.
        group.MapGet("/import/sample.csv", async (OrderImportService svc) =>
        {
            var csv = await svc.BuildSampleCsvAsync();
            var bytes = Encoding.UTF8.GetPreamble().Concat(Encoding.UTF8.GetBytes(csv)).ToArray();
            return Results.File(bytes, "text/csv; charset=utf-8", "pezvo-old-orders-sample.csv");
        });

        // Column contract for the admin UI (labels/help text live in the UI).
        group.MapGet("/import/columns", () => Results.Ok(ApiResponse<object>.Ok(new
        {
            columns = OrderImportPolicy.Columns,
            statuses = OrderImportPolicy.Statuses,
            paymentStatuses = OrderImportPolicy.PaymentStatuses,
            paymentMethods = OrderImportPolicy.PaymentMethods,
            maxOrdersPerBatch = OrderImportPolicy.MaxOrdersPerBatch,
        })));

        // Parse CSV text into orders (no database writes). Excel files are
        // converted to CSV in the admin before calling this.
        group.MapPost("/import/parse", (ParseCsvRequest req) =>
        {
            if (string.IsNullOrWhiteSpace(req?.Csv))
                return Results.BadRequest(ApiResponse.Fail("The file is empty"));
            if (req.Csv.Length > 5 * 1024 * 1024)
                return Results.BadRequest(ApiResponse.Fail("File is too large (max 5 MB)"));
            return Results.Ok(ApiResponse<ParseCsvResponse>.Ok(OrderImportPolicy.ParseOrders(req.Csv)));
        });

        // Validate (dryRun) or create the parsed orders.
        group.MapPost("/import", async (ImportOrdersRequest req, ClaimsPrincipal admin, OrderImportService svc) =>
        {
            if (req?.Orders == null || req.Orders.Count == 0)
                return Results.BadRequest(ApiResponse.Fail("No orders to import"));
            var result = await svc.ImportAsync(req.Orders, req.DryRun, admin.GetUserId());
            return Results.Ok(ApiResponse<ImportOrdersResponse>.Ok(result));
        });

        // Single historical order from the form.
        group.MapPost("/historical", async (ImportOrderDto order, ClaimsPrincipal admin, OrderImportService svc) =>
        {
            var dto = string.IsNullOrWhiteSpace(order.OrderRef)
                ? order with { OrderRef = "MANUAL-" + DateTime.UtcNow.ToString("yyyyMMddHHmmssfff") }
                : order;
            var result = await svc.ImportAsync(new List<ImportOrderDto> { dto }, false, admin.GetUserId());
            var one = result.Results.FirstOrDefault();
            if (one == null || one.Outcome == "error")
                return Results.BadRequest(ApiResponse.Fail(one?.Message ?? "Could not save the order"));
            if (one.Outcome == "skipped")
                return Results.Conflict(ApiResponse.Fail(one.Message ?? "Already exists"));
            return Results.Ok(ApiResponse<ImportOrderResult>.Ok(one));
        });

        return group;
    }
}
