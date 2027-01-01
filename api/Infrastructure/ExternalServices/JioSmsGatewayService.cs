namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Pezvo.API.Application.Interfaces;

/// <summary>
/// Sends OTPs via a personal Android SMS gateway app (e.g. Android SMS Gateway by capcom6).
/// Unlike MSG91, this service owns the OTP lifecycle: generates, stores (hashed in memory),
/// and verifies the code itself. The gateway is treated as a dumb SMS transport.
///
/// Intended for development/internal testing only — sending OTP from a personal SIM to
/// real customers violates TRAI/DLT regulations and Jio's prepaid plan T&Cs.
/// </summary>
public class JioSmsGatewayService : ISmsOtpService
{
    private static readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(15) };

    private readonly IConfiguration _config;
    private readonly IMemoryCache _cache;
    private readonly ILogger<JioSmsGatewayService> _logger;

    public JioSmsGatewayService(IConfiguration config, IMemoryCache cache, ILogger<JioSmsGatewayService> logger)
    {
        _config = config;
        _cache = cache;
        _logger = logger;
    }

    public async Task<SmsOtpResult> SendOtpAsync(string phone, CancellationToken ct = default)
    {
        var expiryMinutes = _config.GetValue<int>("JioGateway:OtpExpiryMinutes", 10);

        // Test-number bypass — same convention as Msg91Service. No SMS sent.
        if (TryGetTestOtp(phone, out var testOtp))
        {
            _cache.Set(CacheKey(phone), HashOtp(testOtp), TimeSpan.FromMinutes(expiryMinutes));
            _logger.LogInformation("Test number {Phone}: cached OTP, skipping Jio gateway", phone);
            return SmsOtpResult.Ok();
        }

        var url = _config["JioGateway:Url"];
        if (string.IsNullOrEmpty(url))
        {
            _logger.LogError("JioGateway:Url not configured");
            return SmsOtpResult.Fail("SMS gateway not configured");
        }

        var otp = GenerateOtp();
        _cache.Set(CacheKey(phone), HashOtp(otp), TimeSpan.FromMinutes(expiryMinutes));

        var template = _config["JioGateway:MessageTemplate"]
            ?? "{otp} is your verification code for Pezvo. Do not share with anyone.";
        var message = template.Replace("{otp}", otp);

        using var req = new HttpRequestMessage(HttpMethod.Post, url);
        AddAuth(req);
        var body = JsonSerializer.Serialize(new
        {
            phone,
            message
        });
        req.Content = new StringContent(body, Encoding.UTF8, "application/json");

        try
        {
            using var res = await _http.SendAsync(req, ct);
            var responseBody = await res.Content.ReadAsStringAsync(ct);
            if (!res.IsSuccessStatusCode)
            {
                _logger.LogWarning("Jio gateway {Status}: {Body}", res.StatusCode, responseBody);
                _cache.Remove(CacheKey(phone));
                return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
            }
            _logger.LogInformation("Jio gateway sent OTP to {Phone}", phone);
            return SmsOtpResult.Ok();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Jio gateway exception for {Phone}", phone);
            _cache.Remove(CacheKey(phone));
            return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
        }
    }

    public Task<SmsOtpResult> VerifyOtpAsync(string phone, string otp, CancellationToken ct = default)
    {
        var stored = _cache.Get<string>(CacheKey(phone));
        if (stored == null)
            return Task.FromResult(SmsOtpResult.Fail("OTP expired or not requested. Please request a new code."));

        if (stored != HashOtp(otp))
            return Task.FromResult(SmsOtpResult.Fail("Invalid OTP"));

        _cache.Remove(CacheKey(phone));
        return Task.FromResult(SmsOtpResult.Ok());
    }

    public Task<SmsOtpResult> ResendOtpAsync(string phone, CancellationToken ct = default)
        => SendOtpAsync(phone, ct);

    private void AddAuth(HttpRequestMessage req)
    {
        var username = _config["JioGateway:Username"];
        var password = _config["JioGateway:Password"];
        if (!string.IsNullOrEmpty(username))
        {
            var creds = Convert.ToBase64String(Encoding.UTF8.GetBytes($"{username}:{password}"));
            req.Headers.Authorization = new AuthenticationHeaderValue("Basic", creds);
        }

        var bearer = _config["JioGateway:BearerToken"];
        if (!string.IsNullOrEmpty(bearer))
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearer);
    }

    private bool TryGetTestOtp(string phone, out string otp)
    {
        otp = string.Empty;
        // Fixed-code test numbers are off unless the server opts in
        // (Sms:EnableTestNumbers), like Email:EnableTestAccounts.
        if (!_config.GetValue<bool>("Sms:EnableTestNumbers", false)) return false;
        // Try JioGateway:TestNumbers first, fall back to shared Msg91:TestNumbers
        var section = _config.GetSection("JioGateway:TestNumbers");
        if (!section.GetChildren().Any())
            section = _config.GetSection("Msg91:TestNumbers");
        foreach (var child in section.GetChildren())
        {
            if (string.Equals(child.Key, phone, StringComparison.Ordinal))
            {
                otp = child.Value ?? string.Empty;
                return !string.IsNullOrEmpty(otp);
            }
        }
        return false;
    }

    private static string GenerateOtp()
    {
        // Cryptographically random 6-digit OTP
        var bytes = RandomNumberGenerator.GetBytes(4);
        var num = BitConverter.ToUInt32(bytes) % 1000000;
        return num.ToString("D6");
    }

    private static string HashOtp(string otp)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(otp));
        return Convert.ToHexString(hash);
    }

    private static string CacheKey(string phone) => $"jio_otp:{phone}";
}
