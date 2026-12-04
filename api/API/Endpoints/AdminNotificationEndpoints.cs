namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;

/// <summary>Admin-only broadcast: send an in-app + push notification to all customers.</summary>
public static class AdminNotificationEndpoints
{
    public record BroadcastRequest(string Title, string Body);

    public static RouteGroupBuilder MapAdminNotificationEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/notifications")
            .WithTags("Admin Notifications")
            .RequireAuthorization("AdminOnly");

        group.MapPost("/broadcast", async (
            BroadcastRequest request,
            INotificationService notifService,
            ILogger<Program> logger) =>
        {
            if (string.IsNullOrWhiteSpace(request.Title) || string.IsNullOrWhiteSpace(request.Body))
                return Results.BadRequest(ApiResponse.Fail("Title and message are required"));

            var recipients = await notifService.BroadcastAsync(request.Title.Trim(), request.Body.Trim());
            logger.LogInformation("Admin broadcast sent to {Count} users", recipients);
            return Results.Ok(ApiResponse<object>.Ok(new { recipients }));
        });

        // History of broadcasts sent (grouped from recipient rows).
        group.MapGet("/history", async (INotificationService notifService) =>
        {
            var history = await notifService.GetBroadcastHistoryAsync();
            return Results.Ok(ApiResponse<object>.Ok(history));
        });

        // Delete a sent broadcast (removes all of its recipient rows).
        group.MapDelete("/history", async (DateTime sentAt, string title, INotificationService notifService) =>
        {
            var result = await notifService.DeleteBroadcastAsync(sentAt, title);
            return result.ToResult();
        });

        return group;
    }
}
