namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Generic email transport over Resend (https://resend.com). Reuses the same
/// credentials as the OTP sender — <c>resend_api_key</c> / <c>resend_from_address</c>
/// resolved from the AppConfig DB table first (so they can be set from admin with
/// no redeploy), falling back to appsettings. Never throws to the caller.
/// </summary>
public class ResendEmailSender : IEmailSender
{
    private const string ResendUrl = "https://api.resend.com/emails";
    private static readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(15) };

    private readonly IConfiguration _config;
    private readonly AppDbContext _db;
    private readonly ILogger<ResendEmailSender> _logger;

    public ResendEmailSender(IConfiguration config, AppDbContext db, ILogger<ResendEmailSender> logger)
    {
        _config = config;
        _db = db;
        _logger = logger;
    }

    private async Task<string?> ResolveAsync(string dbKey, string configKey, CancellationToken ct)
    {
        try
        {
            var value = await _db.AppConfigs
                .Where(c => c.Key == dbKey && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync(ct);
            if (!string.IsNullOrWhiteSpace(value)) return value.Trim();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "AppConfig lookup for {Key} failed; using config fallback", dbKey);
        }
        return _config[configKey];
    }

    public Task<bool> SendAsync(IEnumerable<string> to, string subject, string html, CancellationToken ct = default)
        => SendAsync(to, subject, html, null, ct);

    public async Task<bool> SendAsync(IEnumerable<string> to, string subject, string html, string? text, CancellationToken ct = default)
    {
        var recipients = to
            .Where(e => !string.IsNullOrWhiteSpace(e))
            .Select(e => e.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
        if (recipients.Length == 0) return false;

        var apiKey = await ResolveAsync("resend_api_key", "Email:ResendApiKey", ct);
        var fromAddress = await ResolveAsync("resend_from_address", "Email:FromAddress", ct);
        if (string.IsNullOrEmpty(apiKey) || string.IsNullOrEmpty(fromAddress))
        {
            _logger.LogWarning("Resend not configured; email '{Subject}' not sent", subject);
            return false;
        }

        var payload = string.IsNullOrEmpty(text)
            ? JsonSerializer.Serialize(new { from = fromAddress, to = recipients, subject, html })
            : JsonSerializer.Serialize(new { from = fromAddress, to = recipients, subject, html, text });

        using var req = new HttpRequestMessage(HttpMethod.Post, ResendUrl);
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        req.Content = new StringContent(payload, Encoding.UTF8, "application/json");

        try
        {
            using var res = await _http.SendAsync(req, ct);
            if (!res.IsSuccessStatusCode)
            {
                var body = await res.Content.ReadAsStringAsync(ct);
                _logger.LogWarning("Resend send-email {Status}: {Body}", res.StatusCode, body);
                return false;
            }
            _logger.LogInformation("Resend sent '{Subject}' to {Count} recipient(s)", subject, recipients.Length);
            return true;
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Resend send-email exception for '{Subject}'", subject);
            return false;
        }
    }
}
