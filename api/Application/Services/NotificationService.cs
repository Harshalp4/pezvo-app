namespace Pezvo.API.Application.Services;

using AutoMapper;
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

    public NotificationService(
        IRepository<Domain.Entities.Notification> notifRepo,
        IRepository<User> userRepo,
        IMapper mapper,
        ILogger<NotificationService> logger,
        IRealtimePusher pusher,
        IRepository<DeviceToken> deviceRepo)
    {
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
    public async Task NotifyRidersOfNewJobAsync(
        Guid orderId, string orderNumber, bool isUrgent, string? area,
        string? address = null, int itemCount = 0)
    {
        try
        {
            var tokens = await TokensForAsync(_userRepo.Query()
                .Where(u => u.IsActive
                    && (u.Role == UserRole.Rider || u.Role == UserRole.Operator)));
            if (tokens.Count == 0) return;

            var title = isUrgent ? "⚡ URGENT pickup available" : "New pickup available";
            var body = isUrgent
                ? $"{area ?? "A customer"} needs a pickup now — accept before someone else does."
                : $"Order {orderNumber}{(area != null ? $" · {area}" : "")} is ready to pick up.";
            var channel = isUrgent ? "urgent_jobs" : "new_jobs";

            for (var i = 0; i < tokens.Count; i += 500)
            {
                var batch = tokens.Skip(i).Take(500).ToList();
                try
                {
                    // Data payload — carries everything the ops app needs to
                    // rebuild the incoming-call alert and deep-link to the job.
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
                    };

                    var message = new MulticastMessage
                    {
                        Tokens = batch,
                        Data = data,
                        Android = new AndroidConfig
                        {
                            Priority = Priority.High,
                            // URGENT is DATA-ONLY: no AndroidNotification here, so
                            // the OS does NOT draw its own plain notification and
                            // instead wakes the ops app's background handler, which
                            // builds the FULL-SCREEN-INTENT notification (rings like
                            // an incoming call over the lock screen). A normal
                            // pickup keeps a standard OS notification.
                            Notification = isUrgent
                                ? null
                                : new AndroidNotification
                                {
                                    ChannelId = channel,
                                    Priority = NotificationPriority.MAX,
                                    Sound = "default",
                                    DefaultSound = true,
                                },
                        },
                        Apns = new ApnsConfig
                        {
                            Headers = new Dictionary<string, string>
                            {
                                ["apns-priority"] = "10",
                            },
                            Aps = new Aps
                            {
                                Sound = isUrgent ? "urgent_alert.caf" : "default",
                                ContentAvailable = true,
                            },
                        },
                    };

                    // Normal pickups still carry a Notification block for the
                    // OS to display when the app is closed; urgent ones don't.
                    if (!isUrgent)
                    {
                        message.Notification = new FirebaseAdmin.Messaging.Notification
                        {
                            Title = title,
                            Body = body,
                        };
                    }

                    await FirebaseMessaging.DefaultInstance.SendEachForMulticastAsync(message);
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "New-job FCM batch failed for order {OrderId}", orderId);
                }
            }

            _logger.LogInformation(
                "New-job push ({Urgent}) sent to {Count} rider/operator devices for order {OrderNumber}",
                isUrgent ? "urgent" : "normal", tokens.Count, orderNumber);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "NotifyRidersOfNewJobAsync failed for order {OrderId}", orderId);
        }
    }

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
            var tokens = await ResolvePickupTokensAsync(assignedUserId, operatorsOnly: true);
            await SendPickupPushAsync(tokens, "pickup_reminder", orderId, orderNumber,
                area, title, body, siren);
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
            var tokens = await TokensForAsync(_userRepo.Query()
                .Where(u => u.IsActive
                    && (u.Role == UserRole.Admin || u.Role == UserRole.Operator)));
            await SendPickupPushAsync(tokens, "pickup_escalation", orderId, orderNumber, area,
                "⚠️ Pickup overdue — please call",
                $"Order {orderNumber}{(area != null ? $" · {area}" : "")} hasn't been picked up. Call the rider/customer.",
                siren: true);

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
        string? area, string title, string body, bool siren)
    {
        if (tokens.Count == 0) return;
        var channel = siren ? "urgent_jobs" : "new_jobs";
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
                var message = new MulticastMessage
                {
                    Tokens = batch,
                    Data = data,
                    Android = new AndroidConfig
                    {
                        Priority = Priority.High,
                        // Siren rounds are data-only so the ops app raises its own
                        // full-screen/loud alert; normal reminders carry a notification.
                        Notification = siren ? null : new AndroidNotification
                        {
                            ChannelId = channel,
                            Priority = NotificationPriority.MAX,
                            Sound = "default",
                            DefaultSound = true,
                        },
                    },
                    Apns = new ApnsConfig
                    {
                        Headers = new Dictionary<string, string> { ["apns-priority"] = "10" },
                        Aps = new Aps
                        {
                            Sound = siren ? "urgent_alert.caf" : "default",
                            ContentAvailable = true,
                        },
                    },
                };
                if (!siren)
                {
                    message.Notification = new FirebaseAdmin.Messaging.Notification
                    {
                        Title = title,
                        Body = body,
                    };
                }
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
