namespace Pezvo.API.Application.Interfaces;

public interface ISmsOtpService
{
    Task<SmsOtpResult> SendOtpAsync(string phone, CancellationToken ct = default);
    Task<SmsOtpResult> VerifyOtpAsync(string phone, string otp, CancellationToken ct = default);
    Task<SmsOtpResult> ResendOtpAsync(string phone, CancellationToken ct = default);
}

public record SmsOtpResult(bool Success, string? Error = null, int? RetryAfterSeconds = null)
{
    public static SmsOtpResult Ok() => new(true);
    public static SmsOtpResult Fail(string error) => new(false, error);
}
