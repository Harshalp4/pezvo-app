namespace Pezvo.API.Application.Services;

using AutoMapper;
using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Notification;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public class NotificationService : INotificationService
{
    private readonly IRepository<Domain.Entities.Notification> _notifRepo;
    private readonly IRepository<User> _userRepo;
    private readonly IMapper _mapper;
    private readonly ILogger<NotificationService> _logger;
    private readonly IRealtimePusher _pusher;
    private readonly IRepository<DeviceToken> _deviceRepo;
    private readonly IOrderAlarmResolver? _alarms;

    public NotificationService(
        IRepository<Domain.Entities.Notification> notifRepo,
        IRepository<User> userRepo,
        IMapper mapper,
        ILogger<NotificationService> logger,
        IRealtimePusher pusher,
        IRepository<DeviceToken> deviceRepo,
        IOrderAlarmResolver? alarms = null)
    {
        _alarms = alarms;
        _notifRepo = notifRepo;
        _userRepo = userRepo;
        _deviceRepo = deviceRepo;
        _mapper = mapper;
        _logger = logger;
        _pusher = pusher;
    }

    public async Task<Result<PaginatedResponse<NotificationDto>>> GetNotificationsAsync(Guid userId, int page, int pageSize)
    {
        var query = _notifRepo.Query().Where(n => n.UserId == userId);
        var totalCount = await query.CountAsync();
        var notifications = await query
            .OrderByDescending(n => n.CreatedAt)
            .Skip((page - 1) * pageSize)
            .Take(pageSize)
            .ToListAsync();

        return Result<PaginatedResponse<NotificationDto>>.Success(new PaginatedResponse<NotificationDto>
        {
            Items = notifications.Select(n => _mapper.Map<NotificationDto>(n)).ToList(),
            TotalCount = totalCount, Page = page, PageSize = pageSize
        });
    }

    public async Task<Result<bool>> MarkAsReadAsync(Guid userId, Guid notificationId)
    {
        var notif = await _notifRepo.FirstOrDefaultAsync(n => n.Id == notificationId && n.UserId == userId);
        if (notif == null) return Result<bool>.NotFound("Notification not found");

        notif.IsRead = true;
        _notifRepo.Update(notif);
        await _notifRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> MarkAllAsReadAsync(Guid userId)
    {
        var unread = await _notifRepo.FindAsync(n => n.UserId == userId && !n.IsRead);
        foreach (var notif in unread)
        {
            notif.IsRead = true;
            _notifRepo.Update(notif);
        }
        await _notifRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> DeleteAsync(Guid userId, Guid notificationId)
    {
        var notif = await _notifRepo.FirstOrDefaultAsync(n => n.Id == notificationId && n.UserId == userId);
        if (notif == null) return Result<bool>.NotFound("Notification not found");

        _notifRepo.Remove(notif);
        await _notifRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> DeleteAllAsync(Guid userId)
    {
        var all = await _notifRepo.FindAsync(n => n.UserId == userId);
        foreach (var notif in all) _notifRepo.Remove(notif);
        await _notifRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task SendNotificationAsync(Guid userId, string title, string body, NotificationType type, Guid? orderId = null)
    {
        try
        {
            // Persist to DB
            await _notifRepo.AddAsync(new Domain.Entities.Notification
            {
                Id = Guid.NewGuid(),
                UserId = userId,
                OrderId = orderId,
                Title = title,
                Body = body,
                Type = type
            });
            await _notifRepo.SaveChangesAsync();

            // Live in-app banner for an open app (SignalR). FCM below covers
            // the closed-app case.
            await _pusher.PushToUserAsync(userId, "ReceiveNotification", new
            {
                Title = title,
                Body = body,
                Type = type.ToString(),
                OrderId = orderId?.ToString(),
            });

            // Send FCM to every device this person is signed in on.
            var tokens = await TokensForAsync(_userRepo.Query().Where(u => u.Id == userId));
            if (tokens.Count > 0)
            {
                var message = new MulticastMessage
                {
                    Tokens = tokens,
                    Notification = new FirebaseAdmin.Messaging.Notification
                    {
                        Title = title,
                        Body = body
                    },
                    Data = new Dictionary<string, string>
                    {
                        ["type"] = type.ToString(),
                        ["orderId"] = orderId?.ToString() ?? ""
                    }
                };

                var resp = await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(message);
                await PruneDeadTokensAsync(tokens, resp);
            }
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to send notification to user {UserId}", userId);
        }
    }

    // Admin broadcast: an in-app notification for every active customer, plus a
    // best-effort FCM push (no-ops if Firebase isn't configured). Returns the
    // number of recipients.
    public async Task<int> BroadcastAsync(string title, string body)
    {
        var users = await _userRepo.Query()
            .Where(u => u.IsActive && u.Role == UserRole.Customer)
            .Select(u => new { u.Id })
            .ToListAsync();

        // One shared timestamp for the whole broadcast so the admin history can
        // group all recipient rows back into a single "sent" entry.
        var sentAt = DateTime.UtcNow;
        foreach (var u in users)
        {
            await _notifRepo.AddAsync(new Domain.Entities.Notification
            {
                Id = Guid.NewGuid(),
                UserId = u.Id,
                Title = title,
                Body = body,
                Type = NotificationType.General,
                CreatedAt = sentAt,
            });
        }
        await _notifRepo.SaveChangesAsync();

        // Live in-app banner for every customer with the app open (SignalR).
        // Connected clients get an instant banner; the FCM push below covers
        // closed apps. Errors are non-fatal — the DB rows are already saved.
        foreach (var u in users)
        {
            try
            {
                await _pusher.PushToUserAsync(u.Id, "ReceiveNotification", new
                {
                    Title = title,
                    Body = body,
                    Type = NotificationType.General.ToString(),
                });
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Broadcast SignalR push failed for {UserId}", u.Id);
            }
        }

        // Push to devices that have an FCM token (max 500 tokens per multicast).
        var tokens = await TokensForAsync(
            _userRepo.Query().Where(u => u.IsActive && u.Role == UserRole.Customer));
        for (var i = 0; i < tokens.Count; i += 500)
        {
            var batch = tokens.Skip(i).Take(500).ToList();
            try
            {
                var resp = await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(
                    new MulticastMessage
                    {
                        Tokens = batch,
                        Notification = new FirebaseAdmin.Messaging.Notification
                        {
                            Title = title,
                            Body = body,
                        },
                        Data = new Dictionary<string, string>
                        {
                            ["type"] = NotificationType.General.ToString(),
                        },
                    });
                await PruneDeadTokensAsync(batch, resp);
            }
            catch (Exception ex)
            {
                // In-app notifications are already saved; push is best-effort.
                _logger.LogWarning(ex, "Broadcast FCM push batch failed");
            }
        }

        _logger.LogInformation("Broadcast '{Title}' sent to {Count} users", title, users.Count);
        return users.Count;
    }

    // Admin: reconstruct sent broadcasts by grouping the per-recipient rows that
    // share a Title/Body/timestamp (broadcasts are General-type).
    public async Task<List<BroadcastHistoryDto>> GetBroadcastHistoryAsync()
    {
        return await _notifRepo.Query()
            .Where(n => n.Type == NotificationType.General)
            .GroupBy(n => new { n.Title, n.Body, n.CreatedAt })
            .Select(g => new BroadcastHistoryDto(
                g.Key.Title,
                g.Key.Body,
                g.Key.CreatedAt,
                g.Count(),
                g.Count(n => n.IsRead)))
            .OrderByDescending(x => x.SentAt)
            .Take(100)
            .ToListAsync();
    }

    public async Task<Result<bool>> DeleteBroadcastAsync(DateTime sentAt, string title)
    {
        var rows = await _notifRepo.FindAsync(
            n => n.Type == NotificationType.General && n.Title == title && n.CreatedAt == sentAt);
        if (!rows.Any()) return Result<bool>.NotFound("Broadcast not found");

        foreach (var r in rows) _notifRepo.Remove(r);
        await _notifRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    // ── New-job push to riders + operators (Uber/Swiggy-style) ──────────────
    // Sends a HIGH-priority FCM to every active rider/operator device so a
    // closed or backgrounded app still lights up. Urgent jobs ride the loud
    // "urgent_jobs" channel (the ops app declares it with a custom sound +
    // full-screen intent); normal jobs use "new_jobs". SignalR (app-open) is
    // handled separately by the caller. Best-effort: a Firebase/token failure
    // must never fail the order write.
    public Task NotifyRidersOfNewJobAsync(
        Guid orderId, string orderNumber, bool isUrgent, string? area,
        string? address = null, int itemCount = 0, string careKind = OrderCareKind.Regular)
        => NotifyRidersOfNewJobAsync(orderId, orderNumber, isUrgent, area, address, itemCount, careKind, null);

    public async Task NotifyRidersOfNewJobAsync(
        Guid orderId, string orderNumber, bool isUrgent, string? area, string? address,
        int itemCount, string careKind, JobAlertDetails? details)
    {
        try
        {
            var alarm = await AlarmForAsync(orderId);
            if (alarm.IsOff)
            {
                // Alarm turned off for this order: no push at all. Job lists
                // still show it (SignalR refresh / poll).
                _logger.LogInformation("New-job alarm skipped for order {OrderNumber}: alarm off (test={IsTest})",
                    orderNumber, alarm.IsTest);
                return;
            }
            var tokens = await TokensForAsync(_userRepo.Query()
                .Where(u => u.IsActive
                    && (u.Role == UserRole.Rider || u.Role == UserRole.Operator)));
            if (tokens.Count == 0) return;

            var push = BuildNewJobPush(orderId, orderNumber, isUrgent, area, address, itemCount, careKind,
                details: details, alarm: alarm);

            for (var i = 0; i < tokens.Count; i += 500)
            {
                var batch = tokens.Skip(i).Take(500).ToList();
                try
                {
                    var result = await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(
                        BuildJobMulticast(batch, push));
                    if (result.FailureCount > 0)
                    {
                        _logger.LogWarning(
                            "New-job FCM for order {OrderNumber}: {Ok} delivered to Google, {Failed} failed ({Reasons})",
                            orderNumber, result.SuccessCount, result.FailureCount,
                            string.Join(", ", FailureReasons(result)));
                    }
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "New-job FCM batch failed for order {OrderId}", orderId);
                }
            }

            _logger.LogInformation(
                "New-job push ({Urgent}, {Care}) sent to {Count} rider/operator devices for order {OrderNumber}",
                isUrgent ? "urgent" : "normal", push.CareKind, tokens.Count, orderNumber);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NotifyRidersOfNewJobAsync failed for order {OrderId}", orderId);
        }
    }

    /// <summary>
    /// Alarm self-test from the ops app: the SAME data-only, high-priority job
    /// message the real new-job push sends (same builder), but only to the
    /// caller's own devices, titled "Test alarm" with order number "TEST".
    /// </summary>
    public async Task<TestAlertResult> SendTestJobAlertAsync(Guid userId)
    {
        var tokens = await TokensForAsync(_userRepo.Query().Where(u => u.Id == userId));
        if (tokens.Count == 0)
            return new TestAlertResult(0, 0, new List<string>(), NoDeviceMessage);
        if (FirebaseApp.DefaultInstance == null)
            return new TestAlertResult(0, tokens.Count, new List<string> { "push_not_configured" },
                "Alerts aren't set up on the server yet. Tell the admin.");

        var push = BuildNewJobPush(Guid.Empty, "TEST", isUrgent: false, area: "Test",
            address: "This is only a test", itemCount: 0, careKind: OrderCareKind.Regular,
            titleOverride: "Test alarm", isTest: true);
        BatchResponse result;
        try
        {
            result = await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(
                BuildJobMulticast(tokens, push));
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Test alarm FCM failed for user {UserId}", userId);
            return new TestAlertResult(0, tokens.Count, new List<string> { ex.Message },
                "Couldn't send right now. Check the internet and try again.");
        }
        await PruneDeadTokensAsync(tokens, result);
        var reasons = FailureReasons(result).ToList();
        var message = result.SuccessCount > 0
            ? "Sent. Your phone should ring in a few seconds."
            : "Couldn't reach this device. Log out and in again, and allow notifications.";
        return new TestAlertResult(result.SuccessCount, result.FailureCount, reasons, message);
    }

    /// <summary>Effective alarm of the order (Normal when unknown or on error).</summary>
    private async Task<OrderAlarmInfo> AlarmForAsync(Guid orderId)
    {
        if (_alarms == null || orderId == Guid.Empty) return OrderAlarmInfo.Normal;
        try { return await _alarms.ForOrderAsync(orderId); }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Alarm mode lookup failed for order {OrderId}; ringing as normal", orderId);
            return OrderAlarmInfo.Normal;
        }
    }

    public const string NoDeviceMessage =
        "This device isn't registered for alerts yet. Log out and in again, and allow notifications.";

    /// <summary>Title, body, channel and data of a new-job push. Shared by the real push and the self-test.</summary>
    public record JobPush(string Title, string Body, string Channel, bool Loud, string CareKind,
        Dictionary<string, string> Data);

    /// <summary>
    /// Builds the new-job push. Title = kind + order ("★ PREMIUM pickup ·
    /// PZV-…", "⚡ EXPRESS pickup · …", "New pickup · …"); body = 1–3 short
    /// lines (who/where + slot, what + amount, address), see
    /// <see cref="JobAlertText.NewJobBody"/>. Urgent and Express jobs ride the
    /// loud "urgent_jobs" channel. Every data key is always present (empty
    /// when unknown) so older apps and the self-test see the same shape.
    /// </summary>
    public static JobPush BuildNewJobPush(
        Guid orderId, string orderNumber, bool isUrgent, string? area, string? address,
        int itemCount, string careKind, string? titleOverride = null, bool isTest = false,
        JobAlertDetails? details = null, OrderAlarmInfo? alarm = null)
    {
        alarm ??= OrderAlarmInfo.Normal;
        var care = careKind is OrderCareKind.Express or OrderCareKind.Premium ? careKind : OrderCareKind.Regular;
        var title = titleOverride ?? JobAlertText.NewJobTitle(orderNumber, isUrgent, care);
        var body = isTest
            ? "Test alarm. If you hear this, new job alerts will ring on this phone."
            : JobAlertText.NewJobBody(isUrgent, area, address, itemCount, details);
        // Silent (order alarm or a test order) → the quiet channel, never loud.
        var loud = !alarm.IsSilent && (isUrgent || care == OrderCareKind.Express);
        var channel = alarm.IsSilent ? QuietChannel : loud ? "urgent_jobs" : "new_jobs";
        var slot = details?.SlotLabel ?? (isUrgent ? "As soon as possible" : null);

        // Data payload — carries everything the ops app needs to rebuild the
        // incoming-call alert and deep-link to the job. No phone numbers.
        var data = new Dictionary<string, string>
        {
            ["type"] = "NewJob",
            ["orderId"] = orderId.ToString(),
            ["orderNumber"] = orderNumber,
            ["urgent"] = isUrgent ? "true" : "false",
            ["channel"] = channel,
            ["area"] = area ?? "",
            ["address"] = address ?? "",
            ["itemCount"] = itemCount > 0 ? itemCount.ToString() : "",
            ["careKind"] = care,
            ["customerFirstName"] = JobAlertText.FirstName(details?.CustomerFirstName) ?? "",
            ["slotLabel"] = slot ?? "",
            ["serviceSummary"] = details?.ServiceSummary ?? "",
            ["amount"] = details?.Amount is > 0 ? JobAlertText.Rupees(details.Amount.Value) : "",
            ["title"] = title,
            ["body"] = body,
        };
        if (isTest) data["test"] = "true";
        OrderAlarmPolicy.AddPushKeys(data, alarm);
        return new JobPush(title, body, channel, loud, care, data);
    }

    /// <summary>Ops app channel that shows the alert without sound or full screen.</summary>
    public const string QuietChannel = "quiet_jobs";

    private static MulticastMessage BuildJobMulticast(List<string> tokens, JobPush push) => new()
    {
        Tokens = tokens,
        Data = push.Data,
        Android = new AndroidConfig
        {
            Priority = Priority.High,
            // Every job push is DATA-ONLY on Android: the OS draws nothing
            // itself and wakes the ops app, which raises a full-screen alert
            // that keeps ringing until a rider taps it (like an incoming
            // call), even when closed.
        },
        Apns = new ApnsConfig
        {
            Headers = new Dictionary<string, string>
            {
                ["apns-priority"] = "10",
            },
            Aps = new Aps
            {
                Sound = push.Channel == QuietChannel ? null : push.Loud ? "urgent_alert.caf" : "default",
                ContentAvailable = true,
            },
        },
    };

    private static IEnumerable<string> FailureReasons(BatchResponse result) =>
        result.Responses.Where(r => !r.IsSuccess)
            .Select(r => r.Exception?.MessagingErrorCode?.ToString() ?? r.Exception?.Message ?? "unknown");

    /// <summary>
    /// Pickup reminder for the scheduler. Targets the assigned rider's user when
    /// [assignedUserId] is set, otherwise every operator. [siren]=true uses the
    /// loud urgent channel (T-5 + overdue rounds); false is a normal heads-up.
    /// </summary>
    public async Task NotifyPickupReminderAsync(
        Guid orderId, string orderNumber, string? area, string title, string body,
        bool siren, Guid? assignedUserId)
    {
        try
        {
            var alarm = await AlarmForAsync(orderId);
            if (alarm.IsOff) { LogSkipped("pickup_reminder", orderNumber); return; }
            var tokens = await ResolvePickupTokensAsync(assignedUserId, operatorsOnly: true);
            await SendPickupPushAsync(tokens, "pickup_reminder", orderId, orderNumber,
                area, title, body, siren, alarm: alarm);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NotifyPickupReminderAsync failed for order {OrderId}", orderId);
        }
    }

    /// <summary>
    /// Escalation: a pickup is overdue and has been ignored past the threshold.
    /// Loudly notifies admins + operators (telecaller) to intervene / call.
    /// </summary>
    public async Task NotifyPickupEscalationAsync(Guid orderId, string orderNumber, string? area)
    {
        try
        {
            var alarm = await AlarmForAsync(orderId);
            if (alarm.IsOff) { LogSkipped("pickup_escalation", orderNumber); return; }
            var tokens = await TokensForAsync(_userRepo.Query()
                .Where(u => u.IsActive
                    && (u.Role == UserRole.Admin || u.Role == UserRole.Operator)));
            await SendPickupPushAsync(tokens, "pickup_escalation", orderId, orderNumber, area,
                "⚠️ Pickup overdue — please call",
                $"Order {orderNumber}{(area != null ? $" · {area}" : "")} hasn't been picked up. Call the rider/customer.",
                siren: true, alarm: alarm);

            // Also fire the in-app realtime channel so an open admin/ops screen refreshes.
            try
            {
                await _pusher.PushToRoleAsync("Admin", "PickupOverdue", new { orderId, orderNumber, area });
            }
            catch { /* best-effort */ }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NotifyPickupEscalationAsync failed for order {OrderId}", orderId);
        }
    }

    /// <summary>
    /// Loud staff alert to every active Operator + Admin device (missing
    /// garment, pickup nobody accepted). Same data-only urgent message as the
    /// pickup escalation, so the ops app rings it even when closed.
    /// </summary>
    public Task NotifyStaffAlertAsync(Guid orderId, string orderNumber, string type, string title, string body)
        => NotifyStaffAlertAsync(orderId, orderNumber, type, title, body, null);

    public async Task NotifyStaffAlertAsync(Guid orderId, string orderNumber, string type, string title, string body,
        IReadOnlyDictionary<string, string>? extra)
    {
        try
        {
            var alarm = await AlarmForAsync(orderId);
            if (alarm.IsOff) { LogSkipped(type, orderNumber); return; }
            var tokens = await TokensForAsync(_userRepo.Query()
                .Where(u => u.IsActive
                    && (u.Role == UserRole.Admin || u.Role == UserRole.Operator)));
            await SendPickupPushAsync(tokens, type, orderId, orderNumber,
                extra != null && extra.TryGetValue("area", out var a) ? a : null, title, body, siren: true, extra, alarm);
            try
            {
                await _pusher.PushToRoleAsync("Admin", "StaffAlert", new { type, orderId, orderNumber, title, body });
            }
            catch { /* best-effort */ }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NotifyStaffAlertAsync ({Type}) failed for order {OrderId}", type, orderId);
        }
    }

    private async Task<List<string>> ResolvePickupTokensAsync(Guid? assignedUserId, bool operatorsOnly)
    {
        if (assignedUserId.HasValue)
        {
            return await TokensForAsync(_userRepo.Query()
                .Where(u => u.Id == assignedUserId.Value && u.IsActive));
        }
        // No assignee yet → remind the operator pool.
        return await TokensForAsync(_userRepo.Query()
            .Where(u => u.IsActive && u.Role == UserRole.Operator));
    }

    private async Task SendPickupPushAsync(
        List<string> tokens, string type, Guid orderId, string orderNumber,
        string? area, string title, string body, bool siren,
        IReadOnlyDictionary<string, string>? extra = null, OrderAlarmInfo? alarm = null)
    {
        if (tokens.Count == 0) return;
        alarm ??= OrderAlarmInfo.Normal;
        // Silent order (or a test order on silent): quiet channel, no siren.
        if (alarm.IsSilent) siren = false;
        var channel = alarm.IsSilent ? QuietChannel : siren ? "urgent_jobs" : "new_jobs";
        for (var i = 0; i < tokens.Count; i += 500)
        {
            var batch = tokens.Skip(i).Take(500).ToList();
            try
            {
                var data = new Dictionary<string, string>
                {
                    ["type"] = type,
                    ["orderId"] = orderId.ToString(),
                    ["orderNumber"] = orderNumber,
                    ["urgent"] = siren ? "true" : "false",
                    ["channel"] = channel,
                    ["area"] = area ?? "",
                    // Carry the exact text so the ops app renders it even for the
                    // data-only siren messages (which have no notification block).
                    ["title"] = title,
                    ["body"] = body,
                };
                // Extra facts (slotLabel, customerFirstName, garment…) — never
                // overwrite the routing keys above.
                if (extra != null)
                    foreach (var (k, v) in extra)
                        if (!data.ContainsKey(k) && !string.IsNullOrEmpty(v)) data[k] = v;
                OrderAlarmPolicy.AddPushKeys(data, alarm);
                var message = new MulticastMessage
                {
                    Tokens = batch,
                    Data = data,
                    Android = new AndroidConfig
                    {
                        Priority = Priority.High,
                        // Data-only: the ops app raises its own ringing alert.
                    },
                    Apns = new ApnsConfig
                    {
                        Headers = new Dictionary<string, string> { ["apns-priority"] = "10" },
                        Aps = new Aps
                        {
                            Sound = alarm.IsSilent ? null : siren ? "urgent_alert.caf" : "default",
                            ContentAvailable = true,
                        },
                    },
                };
                await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(message);
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Pickup push batch failed for order {OrderId}", orderId);
            }
        }
        _logger.LogInformation("Pickup {Type} ({Siren}) sent to {Count} devices for order {OrderNumber}",
            type, siren ? "siren" : "normal", tokens.Count, orderNumber);
    }

    private void LogSkipped(string type, string orderNumber) =>
        _logger.LogInformation("Alarm {Type} skipped for order {OrderNumber}: alarm off for this order", type, orderNumber);

    /// Push tokens for a set of people: every registered device, plus the
    /// older single User.FcmToken (accounts not seen since multi-device).
    private async Task<List<string>> TokensForAsync(IQueryable<User> users)
    {
        var ids = users.Select(u => u.Id);
        var devices = await _deviceRepo.Query()
            .Where(d => ids.Contains(d.UserId))
            .Select(d => d.Token)
            .ToListAsync();
        var legacy = await users
            .Where(u => u.FcmToken != null && u.FcmToken != "")
            .Select(u => u.FcmToken!)
            .ToListAsync();
        return devices.Concat(legacy).Distinct().ToList();
    }

    /// Forget tokens Firebase says are gone (app uninstalled, browser
    /// permission revoked), so we stop sending to them.
    private async Task PruneDeadTokensAsync(List<string> tokens, BatchResponse resp)
    {
        try
        {
            var dead = new List<string>();
            for (var i = 0; i < resp.Responses.Count && i < tokens.Count; i++)
            {
                var code = resp.Responses[i].Exception?.MessagingErrorCode;
                if (code is MessagingErrorCode.Unregistered or MessagingErrorCode.SenderIdMismatch)
                    dead.Add(tokens[i]);
            }
            if (dead.Count == 0) return;
            var rows = await _deviceRepo.Query().Where(d => dead.Contains(d.Token)).ToListAsync();
            foreach (var r in rows) _deviceRepo.Remove(r);
            await _deviceRepo.SaveChangesAsync();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Pruning dead push tokens failed");
        }
    }
}
