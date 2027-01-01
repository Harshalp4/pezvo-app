namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Sends email OTPs via Resend (https://resend.com). Like JioSmsGatewayService,
/// this service owns the OTP lifecycle: it generates a cryptographically-random
/// N-digit code, stores its SHA-256 hash in memory, sends the plaintext via
/// Resend, and verifies the code itself. Resend is a dumb email transport.
///
/// A test-email bypass (Email:TestEmails) mirrors Msg91's TestNumbers so App
/// Store / Play review can sign in with a fixed code without a live mailbox.
/// </summary>
public class ResendEmailOtpService : IEmailOtpService
{
    private const string ResendUrl = "https://api.resend.com/emails";
    private static readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(15) };

    private readonly IConfiguration _config;
    private readonly IMemoryCache _cache;
    private readonly AppDbContext _db;
    private readonly ILogger<ResendEmailOtpService> _logger;

    public ResendEmailOtpService(IConfiguration config, IMemoryCache cache, AppDbContext db, ILogger<ResendEmailOtpService> logger)
    {
        _config = config;
        _cache = cache;
        _db = db;
        _logger = logger;
    }

    /// <summary>
    /// Reads a secret/setting from the AppConfig DB table first (so it can be set
    /// without a redeploy or a committed secret), falling back to appsettings/env.
    /// Kept resilient: a DB hiccup just falls back to config.
    /// </summary>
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

    public async Task<SmsOtpResult> SendOtpAsync(string email, CancellationToken ct = default)
    {
        email = Normalize(email);
        var expiryMinutes = _config.GetValue<int>("Email:OtpExpiryMinutes", 10);

        // Test-account bypass — accounts live in the AppConfig DB table under keys
        // `test_otp:{email}` (managed from the admin / DB, so a test login can be
        // added or removed with NO redeploy). No email sent for these.
        var testOtp = await GetTestOtpAsync(email, ct);
        if (!string.IsNullOrEmpty(testOtp))
        {
            _cache.Set(CacheKey(email), HashOtp(testOtp), TimeSpan.FromMinutes(expiryMinutes));
            _cache.Remove(FailsKey(email));
            _logger.LogInformation("Test email {Email}: cached OTP from DB, skipping Resend", email);
            return SmsOtpResult.Ok();
        }

        // Per-email send limit (the IP limit alone can be spread across many
        // IPs). Test accounts above are exempt so store review never locks out.
        var maxSends = _config.GetValue<int>("Email:MaxSendsPerHour", 5);
        var sends = _cache.GetOrCreate(SendsKey(email), e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromHours(1);
            return new Counter();
        })!;
        if (Interlocked.Increment(ref sends.Value) > maxSends)
        {
            _logger.LogWarning("OTP send limit reached for {Email}", email);
            return SmsOtpResult.Fail("Too many codes requested. Please try again in an hour.");
        }

        // Read from the AppConfig DB table first (set via admin — no committed
        // secret, no env var needed), falling back to appsettings/env.
        var apiKey = await ResolveAsync("resend_api_key", "Email:ResendApiKey", ct);
        var fromAddress = await ResolveAsync("resend_from_address", "Email:FromAddress", ct);
        if (string.IsNullOrEmpty(apiKey) || string.IsNullOrEmpty(fromAddress))
        {
            _logger.LogError("Resend not configured: Email:ResendApiKey or Email:FromAddress missing");
            return SmsOtpResult.Fail("Email sign-in is temporarily unavailable. Please try again shortly.");
        }

        var otpLength = _config.GetValue<int>("Email:OtpLength", 6);
        var otp = GenerateOtp(otpLength);
        _cache.Set(CacheKey(email), HashOtp(otp), TimeSpan.FromMinutes(expiryMinutes));
        _cache.Remove(FailsKey(email));

        var html = $"<div style=\"font-family:Arial,sans-serif;font-size:16px;color:#222\">" +
                   $"<p>Your Pezvo verification code is:</p>" +
                   $"<p style=\"font-size:28px;font-weight:bold;letter-spacing:4px\">{otp}</p>" +
                   $"<p>This code expires in {expiryMinutes} minutes. If you didn't request it, you can ignore this email.</p>" +
                   $"</div>";

        var payload = JsonSerializer.Serialize(new
        {
            from = fromAddress,
            to = new[] { email },
            subject = "Your Pezvo verification code",
            html
        });

        using var req = new HttpRequestMessage(HttpMethod.Post, ResendUrl);
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", apiKey);
        req.Content = new StringContent(payload, Encoding.UTF8, "application/json");

        try
        {
            using var res = await _http.SendAsync(req, ct);
            var responseBody = await res.Content.ReadAsStringAsync(ct);
            if (!res.IsSuccessStatusCode)
            {
                _logger.LogWarning("Resend send-email {Status}: {Body}", res.StatusCode, responseBody);
                _cache.Remove(CacheKey(email));
                return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
            }
            _logger.LogInformation("Resend sent OTP email to {Email}", email);
            return SmsOtpResult.Ok();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Resend send-email exception for {Email}", email);
            _cache.Remove(CacheKey(email));
            return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
        }
    }

    public Task<SmsOtpResult> VerifyOtpAsync(string email, string otp, CancellationToken ct = default)
    {
        email = Normalize(email);
        var stored = _cache.Get<string>(CacheKey(email));
        if (stored == null)
            return Task.FromResult(SmsOtpResult.Fail("OTP expired or not requested. Please request a new code."));

        var ok = CryptographicOperations.FixedTimeEquals(
            Encoding.ASCII.GetBytes(stored), Encoding.ASCII.GetBytes(HashOtp(otp ?? string.Empty)));
        if (!ok)
        {
            // After MaxWrongAttempts wrong codes the code is burned, so a
            // 6-digit code can't be guessed within its 10 minutes.
            var maxWrong = _config.GetValue<int>("Email:MaxWrongAttempts", 5);
            var fails = _cache.GetOrCreate(FailsKey(email), e =>
            {
                e.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(30);
                return new Counter();
            })!;
            if (Interlocked.Increment(ref fails.Value) >= maxWrong)
            {
                _cache.Remove(CacheKey(email));
                _cache.Remove(FailsKey(email));
                _logger.LogWarning("OTP burned after {Max} wrong attempts for {Email}", maxWrong, email);
                return Task.FromResult(SmsOtpResult.Fail("Too many wrong codes. Please request a new code."));
            }
            return Task.FromResult(SmsOtpResult.Fail("Invalid OTP"));
        }

        _cache.Remove(CacheKey(email));
        _cache.Remove(FailsKey(email));
        return Task.FromResult(SmsOtpResult.Ok());
    }

    public Task<SmsOtpResult> ResendOtpAsync(string email, CancellationToken ct = default)
        => SendOtpAsync(email, ct);

    /// <summary>
    /// Returns the fixed OTP for a test-login account, or null for a normal account.
    /// Test accounts are rows in the AppConfig table keyed `test_otp:{email}` with
    /// the code as the value — so they can be added/removed from the admin/DB with
    /// no redeploy. A DB hiccup just means "not a test account" (normal email flow).
    /// </summary>
    private async Task<string?> GetTestOtpAsync(string email, CancellationToken ct)
    {
        // Server-controlled opt-in; public/admin content cannot enable this bypass.
        if (!_config.GetValue<bool>("Email:EnableTestAccounts", false)) return null;
        try
        {
            var key = $"test_otp:{email}";
            var value = await _db.AppConfigs
                .Where(c => c.Key == key && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync(ct);
            return string.IsNullOrWhiteSpace(value) ? null : value.Trim();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Test-OTP lookup for {Email} failed; treating as normal account", email);
            return null;
        }
    }

    private static string Normalize(string email) => (email ?? string.Empty).Trim().ToLowerInvariant();

    private static string GenerateOtp(int length)
    {
        if (length < 1) length = 6;
        // Cryptographically random N-digit OTP with no modulo bias for the range.
        var max = (int)Math.Pow(10, length);
        var num = RandomNumberGenerator.GetInt32(0, max);
        return num.ToString(new string('0', length));
    }

    private static string HashOtp(string otp)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(otp));
        return Convert.ToHexString(hash);
    }

    private static string CacheKey(string email) => $"email_otp:{email}";
    private static string FailsKey(string email) => $"email_otp_fails:{email}";
    private static string SendsKey(string email) => $"email_otp_sends:{email}";

    /// <summary>Mutable counter kept in the memory cache.</summary>
    private sealed class Counter { public int Value; }
}
