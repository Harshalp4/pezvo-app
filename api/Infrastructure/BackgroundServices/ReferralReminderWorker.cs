namespace Pezvo.API.Infrastructure.BackgroundServices;

using Pezvo.API.Application.Interfaces;

/// <summary>
/// Every few hours, reminds referrers whose friend joined
/// referral_reminder_days ago (default 7, 0 = off) and hasn't ordered yet that
/// their ₹ reward is waiting. Once per referral (Referral.ReminderSentAt). Only
/// sends between 10:00 and 20:00 IST.
/// </summary>
public class ReferralReminderWorker : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromHours(3);
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<ReferralReminderWorker> _logger;

    public ReferralReminderWorker(IServiceScopeFactory scopeFactory, ILogger<ReferralReminderWorker> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        try { await Task.Delay(TimeSpan.FromSeconds(60), stoppingToken); } catch { return; }
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                var hourIst = DateTime.UtcNow.AddMinutes(330).Hour;
                if (hourIst >= 10 && hourIst < 20)
                {
                    using var scope = _scopeFactory.CreateScope();
                    var referrals = scope.ServiceProvider.GetRequiredService<IReferralService>();
                    var sent = await referrals.SendRemindersAsync(50);
                    if (sent > 0) _logger.LogInformation("Referral reminders sent: {Count}", sent);
                }
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Referral reminder tick failed");
            }
            try { await Task.Delay(Interval, stoppingToken); } catch { break; }
        }
    }
}
