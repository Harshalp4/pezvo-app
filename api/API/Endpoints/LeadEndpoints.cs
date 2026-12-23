namespace Pezvo.API.API.Endpoints;

using FluentValidation;
using Pezvo.API.Application.Services;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Lead;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

public static class LeadEndpoints
{
    /// <summary>
    /// Public callback-lead capture for the marketing website. No auth — the whole
    /// point is that a stranger can leave a number. Guarded by a honeypot field and
    /// a 5/min/IP fixed window.
    /// </summary>
    public static RouteGroupBuilder MapLeadEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/leads").WithTags("Leads");

        // Completed-and-collected revenue, grouped by saved campaign snapshot.
        // Dates are UTC and end-exclusive. No customer details leave this endpoint.
        group.MapGet("/attribution/revenue", async (DateTime from, DateTime to, AppDbContext db, IConfiguration config) =>
        {
            if (from.Kind != DateTimeKind.Utc || to.Kind != DateTimeKind.Utc || to <= from || to - from > TimeSpan.FromDays(93))
                return Results.BadRequest("Use UTC timestamps with Z, a positive range, and at most 93 days.");
            var testUsers = config.GetSection("Marketing:ExcludedUserIds").Get<Guid[]>() ?? [];
            var testOrders = config.GetSection("Marketing:ExcludedOrderIds").Get<Guid[]>() ?? [];
            var rows = await db.Orders.AsNoTracking().Where(o =>
                o.Status == Pezvo.API.Domain.Enums.OrderStatus.Delivered &&
                o.PaymentStatus == Pezvo.API.Domain.Enums.PaymentStatus.Captured &&
                o.DeliveredAt >= from && o.DeliveredAt < to &&
                !testUsers.Contains(o.UserId) && !testOrders.Contains(o.Id) && !o.IsTest &&
                o.Source == "app" && o.LeadSource != "internal_setup_test" && o.LeadSource != "app-open")
                .Select(o => new { o.CampaignUtm, o.LeadSource, o.TotalAmount }).ToListAsync();
            var clean = rows.Where(o => !MarketingRevenuePolicy.IsTestCampaign(o.CampaignUtm));
            var campaigns = clean.GroupBy(o => new { Campaign = o.CampaignUtm ?? "unknown", Method = o.LeadSource ?? "unknown" })
                .Select(g => new { g.Key.Campaign, g.Key.Method, CompletedOrders = g.Count(), CollectedOrderValue = g.Sum(o => o.TotalAmount) }).ToList();
            return Results.Ok(new { from, to, basis = "delivered_at_utc; delivered and captured; order total after discounts; excludes refunded orders; not net accounting revenue", campaigns });
        }).RequireAuthorization("AdminOnly");

        group.MapPost("/install", async (AppInstallRequest req, AppDbContext db) =>
        {
            if (req.InstallationId == Guid.Empty) return Results.BadRequest();
            var campaign = CampaignLabels.Sanitize(req.Utm);
            // Atomic deduplication: retries never count a second first open.
            await db.Database.ExecuteSqlInterpolatedAsync($@"INSERT INTO ""AppInstallations"" (""Id"", ""CampaignUtm"", ""FirstObservedAt"") VALUES ({req.InstallationId}, {campaign}, {DateTime.UtcNow}) ON CONFLICT (""Id"") DO NOTHING");
            return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
        }).RequireRateLimiting("leads");

        group.MapPost("/", async (
            CreateLeadRequest req,
            IValidator<CreateLeadRequest> validator,
            AppDbContext db,
            IHttpClientFactory httpFactory,
            IConfiguration config,
            IServiceScopeFactory scopeFactory,
            ILoggerFactory loggerFactory) =>
        {
            var logger = loggerFactory.CreateLogger("LeadEndpoints");

            // Honeypot: a real browser leaves this empty. Answer 200 so the bot
            // learns nothing about why it failed, but persist nothing.
            if (!string.IsNullOrWhiteSpace(req.Hp))
            {
                logger.LogInformation("Lead rejected: honeypot filled");
                return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
            }

            var validation = await validator.ValidateAsync(req);
            if (!validation.IsValid)
            {
                return Results.BadRequest(ApiResponse.Fail(
                    "Please check the details",
                    validation.Errors.Select(e => e.ErrorMessage).ToList()));
            }

            var lead = new Lead
            {
                Name = req.Name.Trim(),
                Phone = req.Phone.Trim(),
                Pincode = string.IsNullOrWhiteSpace(req.Pincode) ? null : req.Pincode.Trim(),
                Area = string.IsNullOrWhiteSpace(req.Area) ? null : req.Area.Trim(),
                Service = string.IsNullOrWhiteSpace(req.Service) ? null : req.Service.Trim(),
                PreferredSlot = string.IsNullOrWhiteSpace(req.PreferredSlot) ? null : req.PreferredSlot.Trim(),
                Notes = string.IsNullOrWhiteSpace(req.Notes) ? null : req.Notes.Trim(),
                Source = string.IsNullOrWhiteSpace(req.Source) ? "site" : req.Source.Trim(),
                Utm = CampaignLabels.Sanitize(req.Utm),
                Status = "New",
                CreatedAt = DateTime.UtcNow,
            };

            db.Leads.Add(lead);
            await db.SaveChangesAsync();

            // Alert an operator. Fire-and-forget: the caller is a person waiting on
            // a spinner, and a slow webhook must never hold up their confirmation.
            var webhookUrl = config["LeadWebhookUrl"];
            if (!string.IsNullOrWhiteSpace(webhookUrl))
            {
                _ = Task.Run(async () =>
                {
                    try
                    {
                        var client = httpFactory.CreateClient();
                        client.Timeout = TimeSpan.FromSeconds(10);
                        var text =
                            $"New Pezvo callback request\n" +
                            $"Name: {lead.Name}\nPhone: +91 {lead.Phone}\n" +
                            $"Service: {lead.Service ?? "-"}\nArea: {lead.Pincode ?? "-"}\n" +
                            $"Slot: {lead.PreferredSlot ?? "-"}\nSource: {lead.Source}\n" +
                            $"Notes: {lead.Notes ?? "-"}";
                        await client.PostAsJsonAsync(webhookUrl, new { text, lead = new { lead.Id, lead.Name, lead.Phone, lead.Pincode, lead.Service, lead.PreferredSlot, lead.Source, lead.Utm } });
                    }
                    catch (Exception ex)
                    {
                        logger.LogWarning(ex, "Lead webhook failed for {LeadId} — lead is still saved", lead.Id);
                    }
                });
            }
            else
            {
                logger.LogWarning("LeadWebhookUrl is not configured — lead {LeadId} saved but nobody was alerted", lead.Id);
            }

            // Email fallback: alert the configured admins so a callback is never
            // missed when nobody has the portal open. Recipients are managed from
            // admin Settings (lead_alert_emails). Fire-and-forget.
            var alertEmails = await ReadAlertRecipientsAsync(db);
            FireLeadAlertEmail(scopeFactory, logger, alertEmails, lead);

            return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
        })
        .RequireRateLimiting("leads")
        .WithSummary("Submit a callback request from the marketing website");

        // Authenticated in-app callback: app-open ping OR the Bubbles "call me
        // back" button. Name/phone come from the signed-in user; the app only
        // sends a source ("app-open" | "app-bubble") and optional notes. Lands in
        // the same Website Enquiries queue (filter by Source) and fires the same
        // operator webhook, so a caller can ring the customer back.
        group.MapPost("/app", async (
            AppCallbackRequest req,
            System.Security.Claims.ClaimsPrincipal principal,
            AppDbContext db,
            IHttpClientFactory httpFactory,
            IConfiguration config,
            IServiceScopeFactory scopeFactory,
            ILoggerFactory loggerFactory) =>
        {
            var logger = loggerFactory.CreateLogger("LeadEndpoints");
            var uid = principal.GetUserId();
            var u = await db.Users.FindAsync(uid);
            if (u == null) return Results.Unauthorized();

            // Older app versions send passive opens. Accept without a lead or alert.
            if (string.Equals(req.Source?.Trim(), "app-open", StringComparison.OrdinalIgnoreCase))
                return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
            var source = "app-bubble";
            var lead = new Lead
            {
                Name = string.IsNullOrWhiteSpace(u.Name) ? "App user" : u.Name!.Trim(),
                Phone = (u.Phone ?? string.Empty).Trim(),
                Source = source,
                Utm = CampaignLabels.Sanitize(req.Utm),
                Notes = string.IsNullOrWhiteSpace(req.Notes) ? null : req.Notes!.Trim(),
                Status = "New",
                CreatedAt = DateTime.UtcNow,
            };
            db.Leads.Add(lead);
            await db.SaveChangesAsync();

            var webhookUrl = config["LeadWebhookUrl"];
            if (!string.IsNullOrWhiteSpace(webhookUrl))
            {
                _ = Task.Run(async () =>
                {
                    try
                    {
                        var client = httpFactory.CreateClient();
                        client.Timeout = TimeSpan.FromSeconds(10);
                        var text =
                            $"New Pezvo app callback ({lead.Source})\n" +
                            $"Name: {lead.Name}\nPhone: +91 {lead.Phone}\n" +
                            $"Notes: {lead.Notes ?? "-"}";
                        await client.PostAsJsonAsync(webhookUrl, new { text, lead = new { lead.Id, lead.Name, lead.Phone, lead.Source } });
                    }
                    catch (Exception ex)
                    {
                        logger.LogWarning(ex, "App-callback webhook failed for {LeadId} — lead is still saved", lead.Id);
                    }
                });
            }

            var alertEmails = await ReadAlertRecipientsAsync(db);
            FireLeadAlertEmail(scopeFactory, logger, alertEmails, lead);

            return Results.Ok(ApiResponse<object>.Ok(new { ok = true }));
        })
        .RequireAuthorization()
        .WithSummary("Create a callback request from inside the app");

        return group;
    }

    /// <summary>Admin-side list and status updates for captured leads.</summary>
    public static RouteGroupBuilder MapAdminLeadEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/leads")
            .WithTags("Admin Leads")
            .RequireAuthorization("AdminOnly");

        group.MapGet("/", async (
            string? status, string? search, int? page, int? pageSize, int? take,
            AppDbContext db) =>
        {
            var query = db.Leads.AsQueryable();
            if (!string.IsNullOrWhiteSpace(status))
                query = query.Where(l => l.Status == status);

            // Server-side search so pagination stays correct across the whole set.
            if (!string.IsNullOrWhiteSpace(search))
            {
                var q = search.Trim();
                query = query.Where(l =>
                    l.Name.Contains(q) ||
                    l.Phone.Contains(q) ||
                    (l.Pincode != null && l.Pincode.Contains(q)) ||
                    (l.Service != null && l.Service.Contains(q)));
            }

            var total = await query.CountAsync();

            // `take` keeps the old single-list behaviour (used by the alert poller);
            // page/pageSize drive the paginated table.
            var size = Math.Clamp(pageSize ?? take ?? 20, 1, 200);
            var p = Math.Max(page ?? 1, 1);

            var leads = await query
                .OrderByDescending(l => l.CreatedAt)
                .Skip((p - 1) * size)
                .Take(size)
                .Select(l => new LeadDto(
                    l.Id, l.Name, l.Phone, l.Pincode, l.Area, l.Service,
                    l.PreferredSlot, l.Notes, l.Source, l.Utm, l.Status, l.CreatedAt))
                .ToListAsync();

            return Results.Ok(ApiResponse<object>.Ok(new
            {
                total, page = p, pageSize = size, leads
            }));
        });

        group.MapDelete("/{id:guid}", async (Guid id, AppDbContext db) =>
        {
            var lead = await db.Leads.FindAsync(id);
            if (lead == null) return Results.NotFound(ApiResponse.Fail("Lead not found"));
            db.Leads.Remove(lead);
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse.Ok("Enquiry deleted"));
        });

        group.MapPut("/{id:guid}/status", async (Guid id, string status, AppDbContext db) =>
        {
            var lead = await db.Leads.FindAsync(id);
            if (lead == null) return Results.NotFound(ApiResponse.Fail("Lead not found"));

            lead.Status = status;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse.Ok("Status updated"));
        });

        return group;
    }

    // ── lead-alert email helpers ────────────────────────────────────────────────

    /// <summary>Reads the admin-managed recipient list (lead_alert_emails).</summary>
    private static async Task<string?> ReadAlertRecipientsAsync(AppDbContext db)
    {
        try
        {
            return await db.AppConfigs
                .Where(c => c.Key == "lead_alert_emails" && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync();
        }
        catch
        {
            return null; // never block a lead on a config hiccup
        }
    }

    /// <summary>
    /// Fire-and-forget an alert email to the configured admins. Runs in its own DI
    /// scope so it's safe after the request scope (and its DbContext) is gone.
    /// </summary>
    private static void FireLeadAlertEmail(
        IServiceScopeFactory scopeFactory, ILogger logger, string? recipientsRaw, Lead lead)
    {
        if (string.IsNullOrWhiteSpace(recipientsRaw)) return;
        var emails = recipientsRaw.Split(
            new[] { ',', ';', '\n', ' ' },
            StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        if (emails.Length == 0) return;

        var subject = $"📞 New Pezvo callback — {lead.Name}";
        var html = BuildLeadAlertHtml(lead);

        _ = Task.Run(async () =>
        {
            try
            {
                using var scope = scopeFactory.CreateScope();
                var sender = scope.ServiceProvider.GetRequiredService<IEmailSender>();
                await sender.SendAsync(emails, subject, html);
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Lead alert email failed for {LeadId} — lead is still saved", lead.Id);
            }
        });
    }

    private static string BuildLeadAlertHtml(Lead lead)
    {
        string Row(string label, string? value) => string.IsNullOrWhiteSpace(value)
            ? string.Empty
            : $"<tr><td style=\"padding:4px 12px 4px 0;color:#64748b\">{label}</td>" +
              $"<td style=\"padding:4px 0;color:#0f172a;font-weight:600\">{System.Net.WebUtility.HtmlEncode(value)}</td></tr>";

        var when = lead.CreatedAt.ToString("dd MMM yyyy, HH:mm 'UTC'");
        return
            "<div style=\"font-family:Arial,Helvetica,sans-serif;max-width:520px\">" +
            "<h2 style=\"color:#0b409e;margin:0 0 4px\">📞 New callback request</h2>" +
            "<p style=\"color:#475569;margin:0 0 14px\">Nobody may be watching the portal — please call this customer back.</p>" +
            "<table style=\"border-collapse:collapse;font-size:15px\">" +
            Row("Name", lead.Name) +
            Row("Phone", FormatPhone(lead.Phone)) +
            Row("Service", lead.Service) +
            Row("Area / Pincode", lead.Pincode ?? lead.Area) +
            Row("Preferred slot", lead.PreferredSlot) +
            Row("Source", lead.Source) +
            Row("Notes", lead.Notes) +
            Row("Received", when) +
            "</table>" +
            "<p style=\"margin:16px 0 0\"><a href=\"tel:" + FormatPhone(lead.Phone).Replace(" ", "") +
            "\" style=\"background:#0b409e;color:#fff;text-decoration:none;padding:9px 16px;border-radius:8px;font-weight:700\">Call now</a></p>" +
            "</div>";
    }

    /// <summary>Normalises a stored phone to a single +91 form (no doubled prefix).</summary>
    private static string FormatPhone(string? phone)
    {
        var p = (phone ?? string.Empty).Trim();
        if (p.StartsWith('+')) return p;
        var digits = new string(p.Where(char.IsDigit).ToArray());
        return digits.Length > 10 ? "+" + digits : "+91 " + digits;
    }
}
