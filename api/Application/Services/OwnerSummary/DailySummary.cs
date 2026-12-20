namespace Pezvo.API.Application.Services.OwnerSummary;

using System.Globalization;
using System.Net;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.DeliverySlots;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>Builds the morning summary email (plain text + simple HTML).</summary>
public static class DailySummaryEmail
{
    public const int TopItems = 5;

    public static (string Subject, string Text, string Html) Compose(AttentionDto a, string? adminUrl)
    {
        var date = a.Date.ToString("ddd d MMM", CultureInfo.InvariantCulture);
        var subject = a.Total == 0
            ? $"Pezvo morning summary · {date} · all clear"
            : $"Pezvo morning summary · {date} · {a.Total} need{(a.Total == 1 ? "s" : "")} attention";
        var baseUrl = string.IsNullOrWhiteSpace(adminUrl) ? null : adminUrl.TrimEnd('/');

        var text = new StringBuilder();
        text.AppendLine($"Good morning! Here's what needs attention today ({date}).");
        text.AppendLine();
        var html = new StringBuilder();
        html.Append("<div style=\"font-family:Arial,Helvetica,sans-serif;color:#1f2937;max-width:600px\">");
        html.Append($"<h2 style=\"margin:0 0 4px\">Good morning!</h2><p style=\"margin:0 0 16px;color:#6b7280\">What needs attention today ({E(date)}).</p>");

        if (a.Total == 0)
        {
            text.AppendLine("Nothing needs attention. Have a good day!");
            html.Append("<p>Nothing needs attention. Have a good day!</p>");
        }

        // Counts first, then the top orders per section.
        html.Append("<table style=\"border-collapse:collapse;margin-bottom:16px\">");
        foreach (var s in a.Sections)
        {
            text.AppendLine($"{s.Count,3}  {s.Title}");
            var colour = s.Count == 0 ? "#9ca3af" : "#b91c1c";
            html.Append($"<tr><td style=\"padding:2px 12px 2px 0;font-weight:bold;color:{colour};text-align:right\">{s.Count}</td><td style=\"padding:2px 0\">{E(s.Title)}</td></tr>");
        }
        html.Append("</table>");

        foreach (var s in a.Sections.Where(s => s.Count > 0))
        {
            text.AppendLine();
            text.AppendLine($"{s.Title} ({s.Count}) — {s.Hint}");
            html.Append($"<h3 style=\"margin:16px 0 4px;font-size:15px\">{E(s.Title)} ({s.Count})</h3><p style=\"margin:0 0 6px;color:#6b7280;font-size:13px\">{E(s.Hint)}</p><ul style=\"margin:0;padding-left:18px\">");
            foreach (var i in s.Items.Take(TopItems))
            {
                text.AppendLine($"  • #{i.OrderNumber} · {i.CustomerName} · {i.Detail}");
                var num = baseUrl == null
                    ? $"<b>#{E(i.OrderNumber)}</b>"
                    : $"<a href=\"{E(baseUrl)}/orders/{i.OrderId}\"><b>#{E(i.OrderNumber)}</b></a>";
                html.Append($"<li style=\"margin:2px 0\">{num} · {E(i.CustomerName)} · {E(i.Detail)}</li>");
            }
            if (s.Count > TopItems)
            {
                text.AppendLine($"  … and {s.Count - TopItems} more");
                html.Append($"<li style=\"color:#6b7280\">… and {s.Count - TopItems} more</li>");
            }
            html.Append("</ul>");
        }

        text.AppendLine();
        text.AppendLine("Full list: admin dashboard → Needs attention today.");
        html.Append("<p style=\"margin-top:20px;color:#6b7280;font-size:12px\">Full list on the admin dashboard → Needs attention today. Change the address or turn this off in Settings (Daily summary email).</p></div>");
        return (subject, text.ToString(), html.ToString());
    }

    private static string E(string s) => WebUtility.HtmlEncode(s);
}

/// <summary>
/// Sends the summary once per day at or after 08:00 IST. The last-sent date
/// lives in AppConfig so a restart never sends twice and a server that was
/// down at 08:00 still sends when it comes back.
/// </summary>
public class DailySummarySender
{
    public const string EmailKey = "daily_summary_email";
    public const string LastSentKey = "daily_summary_last_sent";
    public static readonly TimeOnly SendAt = new(8, 0);

    private readonly AppDbContext _db;
    private readonly AttentionService _attention;
    private readonly IEmailSender _email;
    private readonly IConfiguration _config;
    private readonly TimeProvider _clock;
    private readonly ILogger<DailySummarySender>? _logger;

    public DailySummarySender(AppDbContext db, AttentionService attention, IEmailSender email, IConfiguration config,
        TimeProvider? clock = null, ILogger<DailySummarySender>? logger = null)
    {
        _db = db;
        _attention = attention;
        _email = email;
        _config = config;
        _clock = clock ?? TimeProvider.System;
        _logger = logger;
    }

    /// <summary>
    /// Recipients: the admin setting when it exists (blank = off, commas for
    /// several), else the configured business email.
    /// </summary>
    public async Task<List<string>> RecipientsAsync(CancellationToken ct = default)
    {
        var row = await _db.AppConfigs.AsNoTracking().FirstOrDefaultAsync(c => c.Key == EmailKey, ct);
        var raw = row != null ? (row.IsActive ? row.Value : "") : _config["Business:SupportEmail"];
        return (raw ?? "").Split(new[] { ',', ';', ' ' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Where(e => e.Contains('@')).Distinct(StringComparer.OrdinalIgnoreCase).ToList();
    }

    /// <summary>
    /// One tick. Returns true when it sent today's email. Claims the day in
    /// AppConfig first (so two ticks can't both send) and gives the claim back
    /// if sending fails, so the next tick retries.
    /// </summary>
    public async Task<bool> RunOnceAsync(CancellationToken ct = default)
    {
        var now = _clock.GetUtcNow().UtcDateTime;
        var local = Ist.Local(now);
        if (TimeOnly.FromDateTime(local) < SendAt) return false;
        var today = DateOnly.FromDateTime(local).ToString("yyyy-MM-dd");

        var to = await RecipientsAsync(ct);
        if (to.Count == 0) return false;

        var row = await _db.AppConfigs.AsNoTracking().FirstOrDefaultAsync(c => c.Key == LastSentKey, ct);
        string previous;
        if (row == null)
        {
            previous = "";
            _db.AppConfigs.Add(new AppConfig
            {
                Id = Guid.NewGuid(), Key = LastSentKey, Value = today, ValueType = "string", IsActive = true,
                Description = "Date the morning summary email was last sent (set automatically).",
                UpdatedAt = now,
            });
            try { await _db.SaveChangesAsync(ct); }
            catch (DbUpdateException) { return false; } // another instance claimed it
        }
        else
        {
            if (row.Value == today) return false;
            previous = row.Value;
            var claimed = await _db.AppConfigs
                .Where(c => c.Key == LastSentKey && c.Value == previous)
                .ExecuteUpdateAsync(s => s.SetProperty(c => c.Value, today).SetProperty(c => c.UpdatedAt, now), ct);
            if (claimed == 0) return false;
        }

        bool sent;
        try
        {
            var summary = await _attention.GetAsync(ct);
            var (subject, text, html) = DailySummaryEmail.Compose(summary, _config["Business:AdminUrl"]);
            sent = await _email.SendAsync(to, subject, html, text, ct);
        }
        catch (Exception ex)
        {
            _logger?.LogWarning(ex, "Morning summary build/send failed");
            sent = false;
        }

        if (!sent)
        {
            // Give the day back so the next tick tries again.
            await _db.AppConfigs.Where(c => c.Key == LastSentKey && c.Value == today)
                .ExecuteUpdateAsync(s => s.SetProperty(c => c.Value, previous), ct);
        }
        return sent;
    }
}
