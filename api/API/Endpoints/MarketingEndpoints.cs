namespace Pezvo.API.API.Endpoints;

using System.Globalization;
using System.Security.Claims;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Marketing;
using Pezvo.API.Application.Services.Marketing;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Marketing attribution: tracked links (/go/{slug}), the customer's install +
/// "How did you hear about Pezvo?" signals, and the admin Channels + Sources pages.
/// </summary>
public static class MarketingEndpoints
{
    /// <summary>
    /// The visitor's IP as seen by our edge. Render/Vercel put the client first
    /// in X-Forwarded-For; the socket address would be the proxy for everyone.
    /// Only ever hashed, never stored.
    /// </summary>
    public static string? ClientIp(HttpContext http)
    {
        var cf = http.Request.Headers["CF-Connecting-IP"].ToString();
        if (!string.IsNullOrWhiteSpace(cf)) return cf.Trim();
        var xff = http.Request.Headers["X-Forwarded-For"].ToString();
        if (!string.IsNullOrWhiteSpace(xff)) return xff.Split(',')[0].Trim();
        return http.Connection.RemoteIpAddress?.ToString();
    }

    public static IEndpointRouteBuilder MapMarketingEndpoints(this IEndpointRouteBuilder routes)
    {
        // Public tracked link: pezvo.in/go/{slug} redirects here (302).
        routes.MapGet("/go/{slug}", async (string slug, HttpContext http, MarketingService marketing, ILogger<Program> logger) =>
        {
            string url;
            try
            {
                url = await marketing.ResolveGoAsync(slug, http.Request.Headers.UserAgent.ToString(), ClientIp(http), DateTime.UtcNow);
            }
            catch (Exception ex)
            {
                // Never strand someone who scanned a poster.
                logger.LogWarning(ex, "Tracked link {Slug} failed; sending to website", slug);
                url = MarketingLinks.Website;
            }
            http.Response.Headers.CacheControl = "no-store";
            return Results.Redirect(url, permanent: false);
        })
        .AllowAnonymous()
        // Behind the host's proxy every visitor shares one socket IP, so the
        // global per-IP limiter would throttle a busy poster for everyone.
        // Click spam is capped per hashed visitor inside ResolveGoAsync.
        .DisableRateLimiting()
        .WithTags("Marketing").ExcludeFromDescription();

        var me = routes.MapGroup("/api").WithTags("Marketing").RequireAuthorization();

        // One-tap "How did you hear about Pezvo?" options + whether it was asked already.
        me.MapGet("/marketing/heard-from", async (ClaimsPrincipal user, MarketingService marketing) =>
        {
            var dto = await marketing.GetHeardFromAsync(user.GetUserId());
            return dto == null ? Results.NotFound(ApiResponse.Fail("User not found"))
                : Results.Ok(ApiResponse<HeardFromOptionsDto>.Ok(dto));
        });

        me.MapPost("/users/me/heard-from", async (ClaimsPrincipal user, HeardFromRequest req, MarketingService marketing) =>
        {
            var error = await marketing.SaveHeardFromAsync(user.GetUserId(), req, DateTime.UtcNow);
            return error == null ? Results.Ok(ApiResponse.Ok()) : Results.BadRequest(ApiResponse.Fail(error));
        });

        // Install signals, sent once by the app after sign-in.
        me.MapPost("/users/me/attribution", async (ClaimsPrincipal user, InstallAttributionRequest req, HttpContext http, MarketingService marketing) =>
        {
            var result = await marketing.RecordInstallAsync(user.GetUserId(), req, ClientIp(http), DateTime.UtcNow);
            return result == null ? Results.NotFound(ApiResponse.Fail("User not found"))
                : Results.Ok(ApiResponse<InstallAttributionResultDto>.Ok(result));
        });

        return routes;
    }

    private static MarketingChannelDto ToDto(MarketingChannel c, List<LinkedPromoDto> promos, int clicks) => new(
        c.Id, c.Slug, c.Name, c.Type, c.SalespersonName, c.Note, c.IsActive, c.CreatedAt,
        MarketingService.TrackedLink(c.Slug), promos, clicks);

    private static async Task<MarketingChannelDto> LoadDtoAsync(AppDbContext db, MarketingChannel c)
    {
        var since = DateTime.UtcNow.AddDays(-30);
        var promos = await db.PromoCodes.AsNoTracking().Where(p => p.MarketingChannelId == c.Id)
            .OrderBy(p => p.Code).Select(p => new LinkedPromoDto(p.Id, p.Code)).ToListAsync();
        var clicks = await db.MarketingClicks.CountAsync(k => k.ChannelId == c.Id && k.At >= since);
        return ToDto(c, promos, clicks);
    }

    private static string? Validate(SaveMarketingChannelRequest req, out string? type)
    {
        type = MarketingLinks.NormalizeType(req.Type);
        if (string.IsNullOrWhiteSpace(req.Name) || req.Name.Trim().Length > 100) return "Name is required (max 100 characters)";
        if (type == null) return "Pick a channel type";
        if (type == "Salesperson" && string.IsNullOrWhiteSpace(req.SalespersonName))
            return "Salesperson name is required (customers pick it in the app)";
        if ((req.SalespersonName?.Trim().Length ?? 0) > 100) return "Salesperson name is too long";
        if ((req.Note?.Trim().Length ?? 0) > 300) return "Note is too long (max 300 characters)";
        return null;
    }

    private static async Task<string?> LinkPromoAsync(AppDbContext db, Guid? promoId, Guid channelId)
    {
        if (promoId == null) return null;
        var promo = await db.PromoCodes.FindAsync(promoId.Value);
        if (promo == null) return "Promo code not found";
        promo.MarketingChannelId = channelId;
        return null;
    }

    public static RouteGroupBuilder MapAdminMarketingEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/marketing")
            .WithTags("Admin Marketing")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce); // GET → marketing.view, else marketing.manage

        group.MapGet("/meta", async (MarketingService marketing) =>
            Results.Ok(ApiResponse<object>.Ok(new
            {
                types = MarketingLinks.Types,
                heardFromOptions = await marketing.HeardFromOptionsAsync(),
                linkBase = MarketingLinks.Website + "/go/",
            })));

        group.MapGet("/channels", async (AppDbContext db) =>
        {
            var since = DateTime.UtcNow.AddDays(-30);
            var channels = await db.MarketingChannels.AsNoTracking()
                .OrderByDescending(c => c.IsActive).ThenBy(c => c.Type).ThenBy(c => c.Name).ToListAsync();
            var promos = await db.PromoCodes.AsNoTracking().Where(p => p.MarketingChannelId != null)
                .OrderBy(p => p.Code).Select(p => new { p.Id, p.Code, p.MarketingChannelId }).ToListAsync();
            var clicks = await db.MarketingClicks.AsNoTracking().Where(k => k.At >= since)
                .GroupBy(k => k.ChannelId).Select(g => new { g.Key, Count = g.Count() })
                .ToDictionaryAsync(x => x.Key, x => x.Count);
            var list = channels.Select(c => ToDto(c,
                promos.Where(p => p.MarketingChannelId == c.Id).Select(p => new LinkedPromoDto(p.Id, p.Code)).ToList(),
                clicks.TryGetValue(c.Id, out var n) ? n : 0)).ToList();
            return Results.Ok(ApiResponse<List<MarketingChannelDto>>.Ok(list));
        });

        group.MapPost("/channels", async (SaveMarketingChannelRequest req, AppDbContext db) =>
        {
            var error = Validate(req, out var type);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));
            var slug = string.IsNullOrWhiteSpace(req.Slug) ? MarketingLinks.Slugify(req.Name) : req.Slug.Trim().ToLowerInvariant();
            if (!MarketingLinks.IsValidSlug(slug))
                return Results.BadRequest(ApiResponse.Fail("Link name may use only a-z, 0-9 and '-' (max 60, no 8+ digits in a row), e.g. meta-diwali"));
            if (await db.MarketingChannels.AnyAsync(c => c.Slug == slug))
                return Results.BadRequest(ApiResponse.Fail($"The link pezvo.in/go/{slug} is already used by another channel"));

            var channel = new MarketingChannel
            {
                Id = Guid.NewGuid(), Slug = slug, Name = req.Name.Trim(), Type = type!,
                SalespersonName = string.IsNullOrWhiteSpace(req.SalespersonName) ? null : req.SalespersonName.Trim(),
                Note = string.IsNullOrWhiteSpace(req.Note) ? null : req.Note.Trim(),
                IsActive = req.IsActive, CreatedAt = DateTime.UtcNow,
            };
            db.MarketingChannels.Add(channel);
            var linkError = await LinkPromoAsync(db, req.PromoCodeId, channel.Id);
            if (linkError != null) return Results.BadRequest(ApiResponse.Fail(linkError));
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<MarketingChannelDto>.Ok(await LoadDtoAsync(db, channel)));
        });

        // Slug is fixed once created: it is printed on posters and QR codes.
        group.MapPut("/channels/{id:guid}", async (Guid id, SaveMarketingChannelRequest req, AppDbContext db) =>
        {
            var channel = await db.MarketingChannels.FindAsync(id);
            if (channel == null) return Results.NotFound(ApiResponse.Fail("Channel not found"));
            var error = Validate(req, out var type);
            if (error != null) return Results.BadRequest(ApiResponse.Fail(error));
            channel.Name = req.Name.Trim();
            channel.Type = type!;
            channel.SalespersonName = string.IsNullOrWhiteSpace(req.SalespersonName) ? null : req.SalespersonName.Trim();
            channel.Note = string.IsNullOrWhiteSpace(req.Note) ? null : req.Note.Trim();
            channel.IsActive = req.IsActive;
            var linkError = await LinkPromoAsync(db, req.PromoCodeId, channel.Id);
            if (linkError != null) return Results.BadRequest(ApiResponse.Fail(linkError));
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<MarketingChannelDto>.Ok(await LoadDtoAsync(db, channel)));
        });

        group.MapPatch("/channels/{id:guid}/deactivate", async (Guid id, AppDbContext db) =>
        {
            var channel = await db.MarketingChannels.FindAsync(id);
            if (channel == null) return Results.NotFound(ApiResponse.Fail("Channel not found"));
            channel.IsActive = false;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<MarketingChannelDto>.Ok(await LoadDtoAsync(db, channel)));
        });

        group.MapPatch("/channels/{id:guid}/activate", async (Guid id, AppDbContext db) =>
        {
            var channel = await db.MarketingChannels.FindAsync(id);
            if (channel == null) return Results.NotFound(ApiResponse.Fail("Channel not found"));
            channel.IsActive = true;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<MarketingChannelDto>.Ok(await LoadDtoAsync(db, channel)));
        });

        // ── Spend per month ────────────────────────────────────────────────
        group.MapGet("/channels/{id:guid}/spend", async (Guid id, AppDbContext db) =>
        {
            var rows = await db.MarketingSpends.AsNoTracking().Where(s => s.ChannelId == id)
                .OrderByDescending(s => s.Month).ToListAsync();
            return Results.Ok(ApiResponse<List<MarketingSpendDto>>.Ok(rows.Select(s =>
                new MarketingSpendDto(s.Id, s.ChannelId, s.Month.ToString("yyyy-MM"), s.Amount, s.Note)).ToList()));
        });

        group.MapPut("/channels/{id:guid}/spend", async (Guid id, SaveMarketingSpendRequest req, AppDbContext db) =>
        {
            if (!await db.MarketingChannels.AnyAsync(c => c.Id == id))
                return Results.NotFound(ApiResponse.Fail("Channel not found"));
            if (!DateOnly.TryParseExact((req.Month ?? "") + "-01", "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var month))
                return Results.BadRequest(ApiResponse.Fail("Month must look like 2026-12"));
            if (req.Amount < 0 || req.Amount > 100_000_000)
                return Results.BadRequest(ApiResponse.Fail("Amount must be between ₹0 and ₹10 crore"));
            var row = await db.MarketingSpends.FirstOrDefaultAsync(s => s.ChannelId == id && s.Month == month);
            if (req.Amount == 0)
            {
                if (row != null) db.MarketingSpends.Remove(row);
            }
            else
            {
                if (row == null)
                {
                    row = new MarketingSpend { Id = Guid.NewGuid(), ChannelId = id, Month = month };
                    db.MarketingSpends.Add(row);
                }
                row.Amount = Math.Round(req.Amount, 2);
                row.Note = MarketingLinks.Truncate(req.Note?.Trim(), 200);
                row.UpdatedAt = DateTime.UtcNow;
            }
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse.Ok());
        });

        // ── Sources report ─────────────────────────────────────────────────
        // Refer & Earn top referrers: full phone numbers only for staff who can
        // manage customers (same rule as Admin → Referrals).
        group.MapGet("/sources", async (string? from, string? to, ClaimsPrincipal user, MarketingService marketing) =>
        {
            var range = ParseRange(from, to);
            if (range == null) return Results.BadRequest(ApiResponse.Fail("Dates must look like 2026-12-01"));
            var perms = user.FindAll("perm").Select(c => c.Value).ToHashSet();
            var full = perms.Contains(Permissions.Wildcard) || perms.Contains("customers.manage");
            var report = await marketing.GetSourcesReportAsync(range.Value.From, range.Value.To, DateTime.UtcNow, full);
            return Results.Ok(ApiResponse<SourcesReportDto>.Ok(report));
        });

        group.MapGet("/sources.csv", async (string? from, string? to, bool? byType, MarketingService marketing) =>
        {
            var range = ParseRange(from, to);
            if (range == null) return Results.BadRequest(ApiResponse.Fail("Dates must look like 2026-12-01"));
            var r = await marketing.GetSourcesReportAsync(range.Value.From, range.Value.To, DateTime.UtcNow);
            var csv = ToCsv(byType == true ? r.ByType : r.Rows, r.Totals);
            return Results.File(Encoding.UTF8.GetBytes(csv), "text/csv; charset=utf-8", $"pezvo-marketing-sources-{r.From}-to-{r.To}.csv");
        });

        // Customer page: "Came from …". Lives under /admin/customers → customers.view.
        routes.MapGroup("/api/admin/customers")
            .WithTags("Admin Marketing")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce)
            .MapGet("/{id:guid}/attribution", async (Guid id, MarketingService marketing) =>
            {
                var dto = await marketing.GetCustomerAttributionAsync(id);
                return dto == null ? Results.NotFound(ApiResponse.Fail("Customer not found"))
                    : Results.Ok(ApiResponse<CustomerAttributionDto>.Ok(dto));
            });

        return group;
    }

    /// <summary>Default: the last 30 IST days including today.</summary>
    public static (DateOnly From, DateOnly To)? ParseRange(string? from, string? to)
    {
        var today = MarketingService.IstToday(DateTime.UtcNow);
        DateOnly f = today.AddDays(-29), t = today;
        if (!string.IsNullOrWhiteSpace(from) && !DateOnly.TryParseExact(from, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out f)) return null;
        if (!string.IsNullOrWhiteSpace(to) && !DateOnly.TryParseExact(to, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out t)) return null;
        if (t < f) (f, t) = (t, f);
        if (t.DayNumber - f.DayNumber > 800) f = t.AddDays(-800);
        return (f, t);
    }

    public static string ToCsv(List<SourceRowDto> rows, SourceRowDto totals)
    {
        static string Q(string? s)
        {
            s ??= "";
            // Neutralise spreadsheet formulas in names typed by admins.
            if (s.Length > 0 && "=+-@".Contains(s[0])) s = "'" + s;
            return "\"" + s.Replace("\"", "\"\"") + "\"";
        }
        static string N(decimal? d) => d?.ToString("0.##", CultureInfo.InvariantCulture) ?? "";
        var sb = new StringBuilder();
        sb.AppendLine("Source,Type,Clicks/QR scans,Android installs via link,Signups,First orders,Repeat customers,Revenue,Discount given,Spend,Cost per customer,Revenue per customer,Repeat rate %");
        foreach (var r in rows.Append(totals))
            sb.AppendLine(string.Join(",", Q(r.Label), Q(r.Type), r.Clicks, r.AndroidInstalls, r.Signups, r.FirstOrders,
                r.RepeatCustomers, N(r.Revenue), N(r.Discount), N(r.Spend), N(r.CostPerCustomer), N(r.RevenuePerCustomer),
                r.RepeatRate?.ToString("0.#", CultureInfo.InvariantCulture) ?? ""));
        return sb.ToString();
    }
}
