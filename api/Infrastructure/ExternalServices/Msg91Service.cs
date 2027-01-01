namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Text.Json;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Pezvo.API.Application.Interfaces;

public class Msg91Service : ISmsOtpService
{
    private const string BaseUrl = "https://control.msg91.com/api/v5";
    private static readonly HttpClient _http = new();

    private readonly IConfiguration _config;
    private readonly ILogger<Msg91Service> _logger;
    private readonly IMemoryCache _cache;

    public Msg91Service(IConfiguration config, ILogger<Msg91Service> logger, IMemoryCache cache)
    {
        _config = config;
        _logger = logger;
        _cache = cache;
    }

    public async Task<SmsOtpResult> SendOtpAsync(string phone, CancellationToken ct = default)
    {
        var mobile = NormalizeMobile(phone);

        if (TryGetTestOtp(phone, out var testOtp))
        {
            _cache.Set(TestCacheKey(mobile), testOtp, TimeSpan.FromMinutes(10));
            _logger.LogInformation("Test number {Mobile}: skipping MSG91, OTP cached", mobile);
            return SmsOtpResult.Ok();
        }

        // DEV BYPASS: when Msg91:DevBypassOtp is set, ANY number logs in with that
        // fixed code and no SMS is sent. Used while MSG91 is not yet provisioned.
        // SECURITY: clear Msg91:DevBypassOtp (env or appsettings) before public launch.
        var bypassOtp = DevBypassOtp();
        if (!string.IsNullOrEmpty(bypassOtp))
        {
            _cache.Set(TestCacheKey(mobile), bypassOtp, TimeSpan.FromMinutes(30));
            _logger.LogWarning("DevBypassOtp active: skipping MSG91 for {Mobile} (REMOVE before production)", mobile);
            return SmsOtpResult.Ok();
        }

        var authKey = _config["Msg91:AuthKey"];
        var templateId = _config["Msg91:TemplateId"];
        if (string.IsNullOrEmpty(authKey) || string.IsNullOrEmpty(templateId))
        {
            _logger.LogError("MSG91 not configured: AuthKey or TemplateId missing");
            return SmsOtpResult.Fail("OTP service not configured");
        }

        var otpLength = _config.GetValue<int>("Msg91:OtpLength", 6);
        var otpExpiry = _config.GetValue<int>("Msg91:OtpExpiryMinutes", 10);
        var senderId = _config["Msg91:SenderId"];

        var url = $"{BaseUrl}/otp?template_id={templateId}&mobile={mobile}&otp_length={otpLength}&otp_expiry={otpExpiry}";
        if (!string.IsNullOrEmpty(senderId)) url += $"&sender={senderId}";

        using var req = new HttpRequestMessage(HttpMethod.Post, url);
        req.Headers.Add("authkey", authKey);
        req.Content = new StringContent("{}", System.Text.Encoding.UTF8, "application/json");

        try
        {
            using var res = await _http.SendAsync(req, ct);
            var body = await res.Content.ReadAsStringAsync(ct);
            if (!res.IsSuccessStatusCode)
            {
                _logger.LogWarning("MSG91 send-otp failed {Status}: {Body}", res.StatusCode, body);
                return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
            }
            var ok = TryReadSuccess(body);
            if (!ok)
            {
                _logger.LogWarning("MSG91 send-otp returned error body: {Body}", body);
                return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
            }
            _logger.LogInformation("MSG91 OTP sent to {Mobile}", mobile);
            return SmsOtpResult.Ok();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "MSG91 send-otp exception for {Mobile}", mobile);
            return SmsOtpResult.Fail("Failed to send OTP. Please try again.");
        }
    }

    public async Task<SmsOtpResult> VerifyOtpAsync(string phone, string otp, CancellationToken ct = default)
    {
        var mobile = NormalizeMobile(phone);

        if (TryGetTestOtp(phone, out var configTestOtp))
        {
            var cachedOtp = _cache.Get<string>(TestCacheKey(mobile));
            var expected = cachedOtp ?? configTestOtp;
            if (string.Equals(otp, expected, StringComparison.Ordinal))
            {
                _cache.Remove(TestCacheKey(mobile));
                return SmsOtpResult.Ok();
            }
            return SmsOtpResult.Fail("Invalid OTP");
        }

        // DEV BYPASS: accept the fixed code for any number while MSG91 is not live.
        var bypassOtp = DevBypassOtp();
        if (!string.IsNullOrEmpty(bypassOtp))
        {
            var cached = _cache.Get<string>(TestCacheKey(mobile));
            var expected = cached ?? bypassOtp;
            if (string.Equals(otp, expected, StringComparison.Ordinal)
                || string.Equals(otp, bypassOtp, StringComparison.Ordinal))
            {
                _cache.Remove(TestCacheKey(mobile));
                return SmsOtpResult.Ok();
            }
            return SmsOtpResult.Fail("Invalid OTP");
        }

        var authKey = _config["Msg91:AuthKey"];
        if (string.IsNullOrEmpty(authKey))
        {
            _logger.LogError("MSG91 not configured: AuthKey missing");
            return SmsOtpResult.Fail("OTP service not configured");
        }

        var url = $"{BaseUrl}/otp/verify?mobile={mobile}&otp={otp}";
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Add("authkey", authKey);

        try
        {
            using var res = await _http.SendAsync(req, ct);
            var body = await res.Content.ReadAsStringAsync(ct);
            if (!res.IsSuccessStatusCode)
            {
                _logger.LogWarning("MSG91 verify-otp HTTP {Status}: {Body}", res.StatusCode, body);
                return SmsOtpResult.Fail("Invalid OTP");
            }
            var ok = TryReadSuccess(body);
            return ok ? SmsOtpResult.Ok() : SmsOtpResult.Fail("Invalid or expired OTP");
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "MSG91 verify-otp exception for {Mobile}", mobile);
            return SmsOtpResult.Fail("Verification failed. Please try again.");
        }
    }

    public async Task<SmsOtpResult> ResendOtpAsync(string phone, CancellationToken ct = default)
    {
        var mobile = NormalizeMobile(phone);
        if (TryGetTestOtp(phone, out _)) return SmsOtpResult.Ok();
        if (!string.IsNullOrEmpty(_config["Msg91:DevBypassOtp"])) return SmsOtpResult.Ok();

        var authKey = _config["Msg91:AuthKey"];
        if (string.IsNullOrEmpty(authKey)) return SmsOtpResult.Fail("OTP service not configured");

        var url = $"{BaseUrl}/otp/retry?mobile={mobile}&retrytype=text";
        using var req = new HttpRequestMessage(HttpMethod.Get, url);
        req.Headers.Add("authkey", authKey);
        try
        {
            using var res = await _http.SendAsync(req, ct);
            var body = await res.Content.ReadAsStringAsync(ct);
            return res.IsSuccessStatusCode && TryReadSuccess(body)
                ? SmsOtpResult.Ok()
                : SmsOtpResult.Fail("Failed to resend OTP");
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "MSG91 resend-otp exception for {Mobile}", mobile);
            return SmsOtpResult.Fail("Failed to resend OTP");
        }
    }

    private static string NormalizeMobile(string phone)
    {
        var digits = new string(phone.Where(char.IsDigit).ToArray());
        if (digits.Length == 10) digits = "91" + digits;
        return digits;
    }

    private bool TryGetTestOtp(string phone, out string otp)
    {
        otp = string.Empty;
        // Fixed-code test numbers are off unless the server opts in
        // (Sms:EnableTestNumbers), like Email:EnableTestAccounts.
        if (!_config.GetValue<bool>("Sms:EnableTestNumbers", false)) return false;
        var section = _config.GetSection("Msg91:TestNumbers");
        if (!section.Exists()) return false;
        var normalized = "+" + NormalizeMobile(phone);
        var rawNumber = NormalizeMobile(phone);
        foreach (var child in section.GetChildren())
        {
            var key = child.Key;
            if (key == phone || key == normalized || key == rawNumber)
            {
                otp = child.Value ?? string.Empty;
                return !string.IsNullOrEmpty(otp);
            }
        }
        return false;
    }

    // The any-number bypass only works with the same opt-in as test numbers.
    private string? DevBypassOtp() =>
        _config.GetValue<bool>("Sms:EnableTestNumbers", false) ? _config["Msg91:DevBypassOtp"] : null;

    private static string TestCacheKey(string mobile) => $"test_otp:{mobile}";

    private static bool TryReadSuccess(string body)
    {
        try
        {
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.TryGetProperty("type", out var type))
            {
                var t = type.GetString();
                return string.Equals(t, "success", StringComparison.OrdinalIgnoreCase);
            }
            return false;
        }
        catch
        {
            return false;
        }
    }
}
