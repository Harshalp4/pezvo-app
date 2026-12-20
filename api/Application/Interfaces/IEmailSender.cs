namespace Pezvo.API.Application.Interfaces;

/// <summary>
/// Generic transactional-email transport (Resend). Deliberately separate from
/// <see cref="IEmailOtpService"/> so any feature — lead alerts, receipts, etc. —
/// can send an email without owning the OTP lifecycle. Reads the same Resend
/// credentials (AppConfig-first, then appsettings) as the OTP sender.
/// </summary>
public interface IEmailSender
{
    /// <summary>
    /// Sends one HTML email to the given recipients. Returns false (never throws)
    /// when nothing was sent — no recipients, missing credentials, or a transport
    /// error — so callers can safely fire-and-forget.
    /// </summary>
    Task<bool> SendAsync(IEnumerable<string> to, string subject, string html, CancellationToken ct = default);

    /// <summary>
    /// Same, with a plain-text part for mail clients that prefer it. Senders
    /// that can't send text fall back to HTML only.
    /// </summary>
    Task<bool> SendAsync(IEnumerable<string> to, string subject, string html, string? text, CancellationToken ct = default)
        => SendAsync(to, subject, html, ct);
}
