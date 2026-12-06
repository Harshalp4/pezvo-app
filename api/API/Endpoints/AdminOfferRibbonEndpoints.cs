namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin management of offer ribbons: create, schedule, pause/resume, delete.
/// Customers only see ribbons through the public GET /api/offer-ribbons.
/// RBAC: banners.view (GET) / banners.manage (others), see Permissions.RequiredFor.
/// </summary>
public static class AdminOfferRibbonEndpoints
{
    public static RouteGroupBuilder MapAdminOfferRibbonEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/offer-ribbons")
            .WithTags("Admin Offer Ribbons")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce);

        group.MapGet("/options", () => Results.Ok(ApiResponse<OfferRibbonOptionsDto>.Ok(new OfferRibbonOptionsDto(
            BannerPolicy.AppRoutes.Select(kv => new BannerRouteOption(kv.Key, kv.Value)).ToList(),
            OfferRibbonPolicy.Screens,
            OfferRibbonPolicy.Styles,
            OfferRibbonPolicy.HomeStyles,
            OfferRibbonPolicy.ActionTypes,
            OfferRibbonPolicy.Audiences))));

        // Coupons the ribbon can link to. Lives under this path so staff with
        // banner access can pick one without needing coupon permissions.
        group.MapGet("/promos", async (AppDbContext db) =>
        {
            var rows = await db.PromoCodes
                .OrderByDescending(p => p.CreatedAt)
                .Select(p => new
                {
                    p.Id, p.Code, p.Title, Type = p.Type.ToString(), p.Value,
                    p.MinOrderAmount, p.MaxDiscountAmount, p.IsActive, p.StartsAt, p.ExpiresAt,
                })
                .ToListAsync();
            return Results.Ok(ApiResponse<object>.Ok(rows));
        });

        group.MapGet("", async (AppDbContext db) =>
        {
            var ribbons = await db.OfferRibbons
                .OrderBy(r => r.DisplayOrder).ThenByDescending(r => r.CreatedAt)
                .ToListAsync();
            var codes = await CodesFor(db, ribbons);
            var now = DateTime.UtcNow;
            return Results.Ok(ApiResponse<List<OfferRibbonAdminDto>>.Ok(ribbons.Select(r => ToDto(r, now, codes)).ToList()));
        });

        group.MapGet("/{id:guid}", async (Guid id, AppDbContext db) =>
        {
            var r = await db.OfferRibbons.FindAsync(id);
            if (r == null) return Results.NotFound(ApiResponse.Fail("Offer ribbon not found"));
            var codes = await CodesFor(db, new[] { r });
            return Results.Ok(ApiResponse<OfferRibbonAdminDto>.Ok(ToDto(r, DateTime.UtcNow, codes)));
        });

        group.MapPost("", async (SaveOfferRibbonRequest req, ClaimsPrincipal admin, AppDbContext db, ILogger<Program> log) =>
        {
            var error = await Validate(req, db);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));

            var r = new OfferRibbon { Id = Guid.NewGuid(), CreatedAt = DateTime.UtcNow, CreatedByAdminId = admin.GetUserId() };
            Apply(r, req);
            Audit(r, admin, "created");
            db.OfferRibbons.Add(r);
            await db.SaveChangesAsync();
            log.LogInformation("Offer ribbon {RibbonId} created by {AdminId}", r.Id, r.CreatedByAdminId);
            var codes = await CodesFor(db, new[] { r });
            return Results.Ok(ApiResponse<OfferRibbonAdminDto>.Ok(ToDto(r, DateTime.UtcNow, codes)));
        });

        group.MapPut("/{id:guid}", async (Guid id, SaveOfferRibbonRequest req, ClaimsPrincipal admin, AppDbContext db) =>
        {
            var r = await db.OfferRibbons.FindAsync(id);
            if (r == null) return Results.NotFound(ApiResponse.Fail("Offer ribbon not found"));
            var error = await Validate(req, db);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));

            Apply(r, req);
            r.UpdatedAt = DateTime.UtcNow;
            r.UpdatedByAdminId = admin.GetUserId();
            Audit(r, admin, "updated");
            await db.SaveChangesAsync();
            var codes = await CodesFor(db, new[] { r });
            return Results.Ok(ApiResponse<OfferRibbonAdminDto>.Ok(ToDto(r, DateTime.UtcNow, codes)));
        });

        group.MapPatch("/{id:guid}/pause", async (Guid id, ClaimsPrincipal admin, AppDbContext db) =>
            await SetActive(id, false, admin, db));

        group.MapPatch("/{id:guid}/resume", async (Guid id, ClaimsPrincipal admin, AppDbContext db) =>
            await SetActive(id, true, admin, db));

        group.MapDelete("/{id:guid}", async (Guid id, ClaimsPrincipal admin, AppDbContext db, ILogger<Program> log) =>
        {
            var r = await db.OfferRibbons.FindAsync(id);
            if (r == null) return Results.NotFound(ApiResponse.Fail("Offer ribbon not found"));
            db.OfferRibbons.Remove(r);
            await db.SaveChangesAsync();
            log.LogInformation("Offer ribbon {RibbonId} deleted by {AdminId}", id, admin.GetUserId());
            return Results.Ok(ApiResponse.Ok("Offer ribbon deleted"));
        });

        return group;
    }

    private static async Task<IResult> SetActive(Guid id, bool active, ClaimsPrincipal admin, AppDbContext db)
    {
        var r = await db.OfferRibbons.FindAsync(id);
        if (r == null) return Results.NotFound(ApiResponse.Fail("Offer ribbon not found"));
        r.IsActive = active;
        r.UpdatedAt = DateTime.UtcNow;
        r.UpdatedByAdminId = admin.GetUserId();
        Audit(r, admin, active ? "resumed" : "paused");
        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse.Ok(active ? "Offer ribbon resumed" : "Offer ribbon paused"));
    }

    private static async Task<string?> Validate(SaveOfferRibbonRequest req, AppDbContext db)
    {
        if (req == null) return "Missing body";
        var actionType = Lower(req.ActionType, OfferRibbonPolicy.ActionApplyCode);
        var screens = OfferRibbonPolicy.NormalizeScreens(req.Screens);
        var serviceIds = OfferRibbonPolicy.NormalizeServiceIds(req.CornerServiceIds);

        var error = OfferRibbonPolicy.Validate(
            req.Text, actionType, req.ActionValue, req.PromoCodeId,
            Lower(req.Style, "gold"), Lower(req.HomeStyle, "ribbon"), req.TicketTitle, req.TicketSubtitle,
            screens, req.CornerLabel, serviceIds,
            Lower(req.Audience, OfferRibbonPolicy.AudienceEveryone), ToUtc(req.StartsAt), ToUtc(req.EndsAt));
        if (error != null) return error;

        if (req.PromoCodeId != null && !await db.PromoCodes.AnyAsync(p => p.Id == req.PromoCodeId))
            return "The selected coupon no longer exists";

        var guids = serviceIds.Where(s => s != OfferRibbonPolicy.AllServices).Select(Guid.Parse).ToList();
        if (guids.Count > 0)
        {
            var found = await db.Services.CountAsync(s => guids.Contains(s.Id));
            if (found != guids.Count) return "One or more selected services no longer exist";
        }
        return null;
    }

    private static void Apply(OfferRibbon r, SaveOfferRibbonRequest req)
    {
        r.Text = req.Text.Trim();
        r.PromoCodeId = req.PromoCodeId;
        r.ActionType = Lower(req.ActionType, OfferRibbonPolicy.ActionApplyCode);
        r.ActionValue = r.ActionType is OfferRibbonPolicy.ActionRoute or OfferRibbonPolicy.ActionUrl
            ? Clean(req.ActionValue) : null;
        r.Style = Lower(req.Style, "gold");
        r.HomeStyle = Lower(req.HomeStyle, "ribbon");
        r.TicketTitle = Clean(req.TicketTitle);
        r.TicketSubtitle = Clean(req.TicketSubtitle);
        r.Screens = string.Join(',', OfferRibbonPolicy.NormalizeScreens(req.Screens));
        r.ShowSideTab = req.ShowSideTab;
        r.CornerLabel = Clean(req.CornerLabel);
        var ids = OfferRibbonPolicy.NormalizeServiceIds(req.CornerServiceIds);
        r.CornerServiceIds = ids.Count == 0 ? null : string.Join(',', ids);
        r.CornerOnBookCard = req.CornerOnBookCard;
        r.CornerOnRewardsCard = req.CornerOnRewardsCard;
        r.Audience = Lower(req.Audience, OfferRibbonPolicy.AudienceEveryone);
        r.StartsAt = ToUtc(req.StartsAt);
        r.EndsAt = ToUtc(req.EndsAt);
        r.ShowCountdown = req.ShowCountdown;
        r.Dismissible = req.Dismissible;
        r.DisplayOrder = req.DisplayOrder;
        r.IsActive = req.IsActive;
    }

    private static async Task<Dictionary<Guid, string>> CodesFor(AppDbContext db, IEnumerable<OfferRibbon> ribbons)
    {
        var ids = ribbons.Where(r => r.PromoCodeId != null).Select(r => r.PromoCodeId!.Value).Distinct().ToList();
        if (ids.Count == 0) return new Dictionary<Guid, string>();
        return await db.PromoCodes.Where(p => ids.Contains(p.Id)).ToDictionaryAsync(p => p.Id, p => p.Code);
    }

    private static string Lower(string? s, string fallback) =>
        string.IsNullOrWhiteSpace(s) ? fallback : s.Trim().ToLowerInvariant();

    private static string? Clean(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();

    private static DateTime? ToUtc(DateTime? d) => d.HasValue
        ? (d.Value.Kind == DateTimeKind.Utc ? d.Value : d.Value.ToUniversalTime())
        : null;

    private static void Audit(OfferRibbon r, ClaimsPrincipal admin, string action)
    {
        var who = admin.FindFirst(ClaimTypes.Email)?.Value ?? admin.GetUserId().ToString();
        var line = $"{DateTime.UtcNow:yyyy-MM-ddTHH:mm:ssZ} {who} {action}";
        r.AuditLog = string.IsNullOrEmpty(r.AuditLog) ? line : r.AuditLog + "\n" + line;
        if (r.AuditLog.Length > 8000) r.AuditLog = r.AuditLog[^8000..];
    }

    private static OfferRibbonAdminDto ToDto(OfferRibbon r, DateTime now, IReadOnlyDictionary<Guid, string> codes) => new(
        r.Id, r.Text, r.PromoCodeId,
        r.PromoCodeId != null && codes.TryGetValue(r.PromoCodeId.Value, out var code) ? code : null,
        r.ActionType, r.ActionValue, r.Style, r.HomeStyle, r.TicketTitle, r.TicketSubtitle,
        OfferRibbonPolicy.SplitCsv(r.Screens), r.ShowSideTab, r.CornerLabel, OfferRibbonPolicy.SplitCsv(r.CornerServiceIds),
        r.CornerOnBookCard, r.CornerOnRewardsCard, r.Audience, r.StartsAt, r.EndsAt, r.ShowCountdown, r.Dismissible,
        r.DisplayOrder, r.IsActive, OfferRibbonPolicy.StatusOf(r, now), r.CreatedAt, r.UpdatedAt, r.AuditLog);
}
