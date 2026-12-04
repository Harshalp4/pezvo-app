namespace Pezvo.API.Application.Interfaces;

public interface IEmailOtpService
{
    Task<SmsOtpResult> SendOtpAsync(string email, CancellationToken ct = default);
    Task<SmsOtpResult> VerifyOtpAsync(string email, string otp, CancellationToken ct = default);
    Task<SmsOtpResult> ResendOtpAsync(string email, CancellationToken ct = default);
}
