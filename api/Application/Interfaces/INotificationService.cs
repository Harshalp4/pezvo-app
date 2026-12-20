namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Notification;
using Pezvo.API.Domain.Enums;

public interface INotificationService
{
    Task<Result<PaginatedResponse<NotificationDto>>> GetNotificationsAsync(Guid userId, int page, int pageSize);
    Task<Result<bool>> MarkAsReadAsync(Guid userId, Guid notificationId);
    Task<Result<bool>> MarkAllAsReadAsync(Guid userId);
    Task<Result<bool>> DeleteAsync(Guid userId, Guid notificationId);
    Task<Result<bool>> DeleteAllAsync(Guid userId);
    Task SendNotificationAsync(Guid userId, string title, string body, NotificationType type, Guid? orderId = null);
    Task<int> BroadcastAsync(string title, string body);

    // High-priority push to every active rider + operator when a job becomes
    // available (Uber/Swiggy-style). Urgent jobs use the loud "urgent_jobs"
    // channel with a full-screen-capable priority; normal jobs use "new_jobs".
    // Fire-and-forget from the caller's perspective — never throws.
    Task NotifyRidersOfNewJobAsync(Guid orderId, string orderNumber, bool isUrgent, string? area, string? address = null, int itemCount = 0, string careKind = "regular");

    // Same push with the extra "who / when / what" lines (customer first name,
    // pickup slot, services, amount). Default keeps older fakes working.
    Task NotifyRidersOfNewJobAsync(Guid orderId, string orderNumber, bool isUrgent, string? area, string? address,
        int itemCount, string careKind, JobAlertDetails? details)
        => NotifyRidersOfNewJobAsync(orderId, orderNumber, isUrgent, area, address, itemCount, careKind);

    // Alarm self-test: the same job push, only to the caller's own devices.
    Task<TestAlertResult> SendTestJobAlertAsync(Guid userId);

    Task NotifyPickupReminderAsync(Guid orderId, string orderNumber, string? area, string title, string body, bool siren, Guid? assignedUserId);

    Task NotifyPickupEscalationAsync(Guid orderId, string orderNumber, string? area);

    // Loud staff alert (urgent channel) to every active Operator + Admin
    // device, e.g. "garment_missing" or "pickup_no_accept". Data carries the
    // type, orderId and orderNumber so a tap opens the order. Never throws.
    Task NotifyStaffAlertAsync(Guid orderId, string orderNumber, string type, string title, string body)
        => Task.CompletedTask;

    // Same, plus extra data keys for the ops app (e.g. area, slotLabel).
    Task NotifyStaffAlertAsync(Guid orderId, string orderNumber, string type, string title, string body,
        IReadOnlyDictionary<string, string>? extra)
        => NotifyStaffAlertAsync(orderId, orderNumber, type, title, body);

    // Admin: history of broadcasts that were sent (grouped from recipient rows).
    Task<List<BroadcastHistoryDto>> GetBroadcastHistoryAsync();
    Task<Result<bool>> DeleteBroadcastAsync(DateTime sentAt, string title);
}

/// <summary>Firebase per-token outcome of an alarm self-test, plus a plain message for staff.</summary>
/// <summary>Extra facts for a new-job alarm. Every field optional; never a phone number.</summary>
public record JobAlertDetails(
    string? CustomerFirstName = null,
    string? SlotLabel = null,
    string? ServiceSummary = null,
    decimal? Amount = null);

public record TestAlertResult(int Sent, int Failed, List<string> Reasons, string Message);

public record BroadcastHistoryDto(string Title, string Body, DateTime SentAt, int RecipientCount, int ReadCount);
