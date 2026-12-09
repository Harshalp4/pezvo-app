namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.DTOs.Common;
using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;

/// <summary>Admin-only broadcast: send an in-app + push notification to all customers.</summary>
public static class AdminNotificationEndpoints
{
    public record BroadcastRequest(string Title, string Body);
    public record TestPushRequest(string Phone);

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

        // Test push to ONE person's devices, by phone. Also answers "is push
        // set up on the server?" so the admin can check the Firebase key.
        group.MapPost("/test", async (TestPushRequest request, AppDbContext db) =>
        {
            var pushReady = FirebaseApp.DefaultInstance != null;
            var digits = new string((request.Phone ?? "").Where(char.IsDigit).ToArray());
            if (digits.Length == 12 && digits.StartsWith("91")) digits = digits[2..];
            if (digits.Length != 10)
                return Results.BadRequest(ApiResponse.Fail("Enter a 10-digit mobile number"));
            var forms = new[] { "+91" + digits, digits, "91" + digits };
            var user = await db.Users.AsNoTracking()
                .Where(u => forms.Contains(u.Phone) && !u.IsDeleted)
                .Select(u => new { u.Id, u.Name, u.FcmToken })
                .FirstOrDefaultAsync();
            if (user == null)
                return Results.Ok(ApiResponse<object>.Ok(new { pushReady, found = false, devices = 0, delivered = 0, failed = 0, errors = Array.Empty<string>() }));

            var tokens = await db.DeviceTokens.AsNoTracking()
                .Where(d => d.UserId == user.Id).Select(d => d.Token).ToListAsync();
            if (!string.IsNullOrEmpty(user.FcmToken)) tokens.Add(user.FcmToken);
            tokens = tokens.Distinct().ToList();

            int delivered = 0, failed = 0;
            var errors = new List<string>();
            if (pushReady && tokens.Count > 0)
            {
                var resp = await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(new MulticastMessage
                {
                    Tokens = tokens,
                    Notification = new FirebaseAdmin.Messaging.Notification
                    {
                        Title = "Test from Pezvo",
                        Body = "Push notifications are working on this device.",
                    },
                    Data = new Dictionary<string, string> { ["type"] = "General" },
                });
                delivered = resp.SuccessCount;
                failed = resp.FailureCount;
                errors = resp.Responses.Where(r => !r.IsSuccess)
                    .Select(r => r.Exception?.MessagingErrorCode?.ToString() ?? r.Exception?.Message ?? "Unknown")
                    .Distinct().ToList();
            }
            return Results.Ok(ApiResponse<object>.Ok(new
            {
                pushReady,
                found = true,
                name = user.Name,
                devices = tokens.Count,
                delivered,
                failed,
                errors,
            }));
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
