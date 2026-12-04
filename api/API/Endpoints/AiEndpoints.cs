namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Ai;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.ExternalServices;

/// <summary>
/// AI assistant endpoints (Book with AI + vision). All are JWT-protected so only
/// signed-in customers reach them; the Anthropic key stays server-side in IAiService.
/// The model returns loose intent; the endpoint resolves it to REAL slot/service
/// IDs from the live catalog so no slot can be hallucinated.
/// </summary>
public static class AiEndpoints
{
    public static RouteGroupBuilder MapAiEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/ai").WithTags("AI").RequireAuthorization();

        // Is the feature on? (drives whether the app shows the "Book with AI" entry.)
        group.MapGet("/enabled", async (IAiService ai, CancellationToken ct) =>
        {
            var on = await ai.IsEnabledAsync(ct);
            return Results.Ok(ApiResponse<object>.Ok(new { enabled = on }));
        });

        // Phase 1: natural-language / voice booking → resolved confirm payload.
        group.MapPost("/parse-booking", async (
            ClaimsPrincipal user,
            ParseBookingRequest req,
            IAiService ai,
            IAiUsageGuard guard,
            IOrderService orderService,
            IRepository<Domain.Entities.Service> serviceRepo,
            AppDbContext db,
            CancellationToken ct) =>
        {
            if (string.IsNullOrWhiteSpace(req.Text))
                return Results.BadRequest(ApiResponse.Fail("Say what you'd like to book."));
            if (!await ai.IsEnabledAsync(ct))
                return Results.Ok(ApiResponse<ParseBookingResponse>.Ok(
                    new ParseBookingResponse(false, "AI booking isn't available right now.", null)));

            // Cost/abuse guard — reject over-long, rate-limited, or globally-
            // capped requests BEFORE spending an Anthropic call.
            var guardCheck = await guard.CheckAsync(user.GetUserId(), req.Text.Length, ct);
            if (guardCheck.Decision != AiGuardDecision.Allow)
                return Results.Ok(ApiResponse<ParseBookingResponse>.Ok(
                    new ParseBookingResponse(false, GuardMessage(guardCheck.Decision), null)));

            // Saved address labels help the model match "home"/"work" without us
            // ever sending it PII — labels only.
            var labels = req.AddressLabels ?? await db.Addresses
                .Where(a => a.UserId == user.GetUserId() && !a.IsDeleted && a.Label != "")
                .Select(a => a.Label)
                .ToListAsync(ct);

            var intent = await ai.ParseBookingAsync(req.Text, labels, ct);
            if (!intent.Understood)
                return Results.Ok(ApiResponse<ParseBookingResponse>.Ok(
                    new ParseBookingResponse(false,
                        string.IsNullOrWhiteSpace(intent.Reply)
                            ? "I didn't catch a booking there — try \"pickup tomorrow evening for dry clean\"."
                            : intent.Reply,
                        null)));

            // ── resolve service (fuzzy match the 3 canonical keys to the catalog) ──
            var services = await serviceRepo.Query().Where(s => s.IsActive).ToListAsync(ct);
            var svc = ResolveService(services, intent.Service);

            // ── resolve date + slot ──
            var date = ResolveDate(intent.Day);
            Guid? slotId = null;
            string? slotLabel = null;
            DateOnly? slotDate = null;
            if (date is not null)
            {
                var slotsRes = await orderService.GetAvailableSlotsAsync(date.Value);
                var slots = slotsRes.IsSuccess ? slotsRes.Value : null;
                var slot = PickSlot(slots, intent.Part);
                if (slot is not null)
                {
                    slotId = slot.Id;
                    slotDate = slot.Date ?? date;
                    slotLabel = $"{FormatDay(date.Value)} · {slot.StartTime:h:mm tt}–{slot.EndTime:h:mm tt}";
                }
            }

            var booking = new ResolvedBooking(
                svc?.Id, svc?.Name, svc?.Emoji,
                slotId, slotDate, slotLabel,
                intent.Address, intent.Urgency, intent.Confidence, intent.Items);

            return Results.Ok(ApiResponse<ParseBookingResponse>.Ok(
                new ParseBookingResponse(true, intent.Reply, booking)));
        });

        // Phase 3/4: vision — photo → garment list (mode "count") or care/stain advice (mode "care").
        group.MapPost("/parse-image", async (
            ClaimsPrincipal user,
            ParseImageRequest req,
            IAiService ai,
            IAiUsageGuard guard,
            CancellationToken ct) =>
        {
            if (string.IsNullOrWhiteSpace(req.ImageBase64))
                return Results.BadRequest(ApiResponse.Fail("No image provided."));
            if (!await ai.IsEnabledAsync(ct))
                return Results.Ok(ApiResponse<ParseImageResponse>.Ok(
                    new ParseImageResponse(req.Mode ?? "count", null, null,
                        "AI photo help isn't available right now.")));

            // Vision calls are pricier — same rate/global-cap guard applies.
            var guardCheck = await guard.CheckAsync(user.GetUserId(), 0, ct);
            if (guardCheck.Decision != AiGuardDecision.Allow)
                return Results.Ok(ApiResponse<ParseImageResponse>.Ok(
                    new ParseImageResponse(req.Mode ?? "count", null, null,
                        GuardMessage(guardCheck.Decision))));

            byte[] bytes;
            try { bytes = Convert.FromBase64String(req.ImageBase64); }
            catch { return Results.BadRequest(ApiResponse.Fail("Invalid image data.")); }

            // Guard payload size (~7MB of base64 ≈ 5MB image).
            if (bytes.Length > 5 * 1024 * 1024)
                return Results.BadRequest(ApiResponse.Fail("Image too large — please use a smaller photo."));

            var media = string.IsNullOrWhiteSpace(req.MediaType) ? "image/jpeg" : req.MediaType!;
            var result = await ai.ParseImageAsync(bytes, media, req.Mode ?? "count", ct);
            return Results.Ok(ApiResponse<ParseImageResponse>.Ok(result));
        });

        return group;
    }

    // A friendly, in-chat message for each guard outcome (never an HTTP error,
    // so Bubbles just shows it as a reply and the customer can book manually).
    private static string GuardMessage(AiGuardDecision d) => d switch
    {
        AiGuardDecision.TooLong =>
            "That's a bit long for me — keep it short, like \"pickup tomorrow evening for dry clean\".",
        AiGuardDecision.RateLimited =>
            "I'm getting a lot of requests right now — give me a minute, or tap the basket to book manually. 🧺",
        AiGuardDecision.GloballyCapped =>
            "Our assistant is taking a quick breather — please book manually for now, it's just as fast. 🧺",
        _ => "AI booking isn't available right now.",
    };

    // ── resolution helpers ───────────────────────────────────────────────────────

    private static Domain.Entities.Service? ResolveService(
        List<Domain.Entities.Service> services, string? key)
    {
        if (services.Count == 0) return null;
        if (string.IsNullOrWhiteSpace(key)) return null;

        // Map the canonical key to words we expect in the catalog Name/Category.
        var needles = key.ToLowerInvariant() switch
        {
            "dry_clean" => new[] { "dry" },
            "wash_iron" => new[] { "iron", "wash & iron", "wash and iron" },
            "wash_fold" => new[] { "fold", "wash & fold", "wash and fold" },
            _ => new[] { key.Replace('_', ' ') },
        };

        foreach (var n in needles)
        {
            var hit = services.FirstOrDefault(s =>
                (s.Name?.ToLowerInvariant().Contains(n) ?? false) ||
                (s.Category?.ToLowerInvariant().Contains(n) ?? false));
            if (hit is not null) return hit;
        }
        return null;
    }

    private static DateOnly? ResolveDate(string? day)
    {
        if (string.IsNullOrWhiteSpace(day)) return null;
        // App is India-only; resolve "today"/"tomorrow" against IST, not UTC.
        var istToday = DateOnly.FromDateTime(DateTime.UtcNow.AddHours(5).AddMinutes(30));
        return day.Trim().ToLowerInvariant() switch
        {
            "today" => istToday,
            "tomorrow" => istToday.AddDays(1),
            _ => DateOnly.TryParse(day, out var d) ? d : null,
        };
    }

    private static SlotDto? PickSlot(List<SlotDto>? slots, string? part)
    {
        if (slots is null || slots.Count == 0) return null;
        var open = slots.Where(s => s.Available > 0).ToList();
        if (open.Count == 0) open = slots;

        // Match the requested part of day; fall back to the earliest open slot.
        var (from, to) = part?.ToLowerInvariant() switch
        {
            "morning" => (new TimeOnly(0, 0), new TimeOnly(11, 59)),
            "afternoon" => (new TimeOnly(12, 0), new TimeOnly(16, 59)),
            "evening" => (new TimeOnly(17, 0), new TimeOnly(23, 59)),
            _ => (TimeOnly.MinValue, TimeOnly.MaxValue),
        };

        var inWindow = open
            .Where(s => s.StartTime >= from && s.StartTime <= to)
            .OrderBy(s => s.StartTime)
            .FirstOrDefault();
        return inWindow ?? open.OrderBy(s => s.StartTime).FirstOrDefault();
    }

    private static string FormatDay(DateOnly date)
    {
        var istToday = DateOnly.FromDateTime(DateTime.UtcNow.AddHours(5).AddMinutes(30));
        if (date == istToday) return "Today";
        if (date == istToday.AddDays(1)) return "Tomorrow";
        return date.ToString("ddd, d MMM");
    }
}
