namespace Pezvo.API.Infrastructure.BackgroundServices;

using Pezvo.API.Application.Services.OwnerSummary;

/// <summary>
/// Owner's morning summary email (08:00 Asia/Kolkata). Ticks every 5 minutes;
/// DailySummarySender decides whether today's email is due and records the
/// sent date in AppConfig, so restarts never double-send.
/// </summary>
public class DailySummaryWorker : BackgroundService
{
    private static readonly TimeSpan Interval = TimeSpan.FromMinutes(5);

    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<DailySummaryWorker> _logger;

    public DailySummaryWorker(IServiceScopeFactory scopeFactory, ILogger<DailySummaryWorker> logger)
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
                using var scope = _scopeFactory.CreateScope();
                var sender = scope.ServiceProvider.GetRequiredService<DailySummarySender>();
                if (await sender.RunOnceAsync(stoppingToken))
                    _logger.LogInformation("Morning summary email sent");
            }
            catch (Exception ex)
            {
                _logger.LogWarning(ex, "Morning summary tick failed");
            }
            try { await Task.Delay(Interval, stoppingToken); } catch { break; }
        }
    }
}
