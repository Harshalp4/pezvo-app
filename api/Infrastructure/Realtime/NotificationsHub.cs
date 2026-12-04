namespace Pezvo.API.Infrastructure.Realtime;

using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;

/// <summary>
/// Single notification hub for the operations app. Connections are
/// auto-grouped by role on connect so server code can broadcast to "all
/// facility staff" or "all riders" without tracking individual connection ids.
///
/// The Flutter clients (rider + facility) call /hubs/notifications and listen
/// for the "ReceiveNotification" event. JWT auth comes in via the
/// ?access_token=... query string — see Program.cs for the OnMessageReceived
/// hook that lifts it onto the request.
/// </summary>
[Authorize]
public class NotificationsHub : Hub
{
    public override async Task OnConnectedAsync()
    {
        foreach (var role in GetRoles())
        {
            await Groups.AddToGroupAsync(Context.ConnectionId, $"role:{role}");
        }
        await base.OnConnectedAsync();
    }

    public override async Task OnDisconnectedAsync(Exception? exception)
    {
        foreach (var role in GetRoles())
        {
            await Groups.RemoveFromGroupAsync(Context.ConnectionId, $"role:{role}");
        }
        await base.OnDisconnectedAsync(exception);
    }

    /// <summary>
    /// Returns the distinct, non-empty role claim values on the connection.
    /// An Operator JWT carries multiple role claims (e.g. Operator, Rider,
    /// FacilityStaff) — we must join a group for each so pushes to any of
    /// those roles reach the operator. A plain Rider still joins only role:Rider.
    /// </summary>
    private IEnumerable<string> GetRoles()
    {
        return (Context.User?.FindAll(ClaimTypes.Role) ?? Enumerable.Empty<Claim>())
            .Select(c => c.Value)
            .Where(v => !string.IsNullOrEmpty(v))
            .Distinct();
    }
}
