namespace Pezvo.API.Application.Services.Rewards;

using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public record CoinConversionPreviewDto(
    int Customers,
    long TotalCoins,
    decimal TotalRupees,
    int Rate,
    bool SkipTestCustomers,
    int TestCustomersSkipped,
    string MessageTemplate,
    string? LastRun);

public record CoinConversionResultDto(
    int Converted,
    long TotalCoins,
    decimal TotalRupees,
    int Rate,
    int TestCustomersSkipped,
    int Failed);

public record ConvertCoinsAdminRequest(bool SkipTestCustomers = true);

/// <summary>
/// Admin-triggered "convert all coins to Pezvo Cash". Never runs by itself.
/// Each customer's remaining coins become whole rupees (rounded down) at
/// coin_conversion_rate: a coin ledger debit, a wallet credit
/// (WalletTxnType.CoinsConverted) and CoinBalance = 0, in one transaction per
/// customer. Safe to re-run: only balances still above 0 are touched, and the
/// coin balance is claimed with a conditional update so two runs can't both
/// credit the same coins.
/// </summary>
public class CoinConversionService
{
    public const string LastRunKey = "coin_conversion_last_run";

    private readonly AppDbContext _db;
    private readonly IWalletService _wallet;
    private readonly INotificationService _notifications;
    private readonly ILogger<CoinConversionService> _logger;

    public CoinConversionService(AppDbContext db, IWalletService wallet, INotificationService notifications,
        ILogger<CoinConversionService> logger)
    {
        _db = db;
        _wallet = wallet;
        _notifications = notifications;
        _logger = logger;
    }

    private async Task<(List<(Guid Id, int Coins)> Rows, int TestSkipped)> CandidatesAsync(bool skipTest)
    {
        var testPhones = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == OrderAlarmPolicy.TestPhonesKey)
            .Select(c => c.Value).FirstOrDefaultAsync();
        var users = await _db.Users.AsNoTracking()
            .Where(u => u.CoinBalance > 0)
            .Select(u => new { u.Id, u.CoinBalance, u.IsTestCustomer, u.Phone })
            .ToListAsync();
        var rows = new List<(Guid, int)>();
        var skipped = 0;
        foreach (var u in users)
        {
            var isTest = u.IsTestCustomer || OrderAlarmPolicy.IsTestPhone(u.Phone, testPhones);
            if (skipTest && isTest) { skipped++; continue; }
            rows.Add((u.Id, u.CoinBalance));
        }
        return (rows, skipped);
    }

    public async Task<CoinConversionPreviewDto> PreviewAsync(bool skipTestCustomers)
    {
        var rules = await RewardConfig.LoadAsync(_db);
        var (rows, skipped) = await CandidatesAsync(skipTestCustomers);
        var lastRun = await _db.AppConfigs.AsNoTracking()
            .Where(c => c.Key == LastRunKey).Select(c => c.Value).FirstOrDefaultAsync();
        return new CoinConversionPreviewDto(
            rows.Count,
            rows.Sum(r => (long)r.Coins),
            rows.Sum(r => RewardConfig.CoinsToRupees(r.Coins, rules.CoinConversionRate)),
            rules.CoinConversionRate,
            skipTestCustomers,
            skipped,
            rules.CoinConversionMessage,
            lastRun);
    }

    public async Task<CoinConversionResultDto> ConvertAllAsync(bool skipTestCustomers, Guid adminId)
    {
        var rules = await RewardConfig.LoadAsync(_db);
        var (rows, skipped) = await CandidatesAsync(skipTestCustomers);
        var converted = 0; var failed = 0;
        long coinsTotal = 0; decimal rupeesTotal = 0m;
        var notify = new List<(Guid Id, int Coins, decimal Rupees)>();

        foreach (var (id, _) in rows)
        {
            try
            {
                var r = await ConvertOneAsync(id, rules.CoinConversionRate);
                if (r == null) continue;
                converted++;
                coinsTotal += r.Value.Coins;
                rupeesTotal += r.Value.Rupees;
                if (r.Value.Rupees > 0) notify.Add((id, r.Value.Coins, r.Value.Rupees));
            }
            catch (Exception ex)
            {
                failed++;
                _db.ChangeTracker.Clear();
                _logger.LogError(ex, "Coin conversion failed for user {UserId}", id);
            }
        }

        foreach (var n in notify)
        {
            try
            {
                await _notifications.SendNotificationAsync(n.Id, "Your coins are now Pezvo Cash",
                    RewardConfig.ConversionMessage(rules.CoinConversionMessage, n.Coins, n.Rupees), NotificationType.Coins);
            }
            catch (Exception ex) { _logger.LogWarning(ex, "Coin conversion notification failed for {UserId}", n.Id); }
        }

        var summary = JsonSerializer.Serialize(new
        {
            at = DateTime.UtcNow, by = adminId, customers = converted, coins = coinsTotal, rupees = rupeesTotal,
            rate = rules.CoinConversionRate, skippedTest = skipped, failed,
        });
        var row = await _db.AppConfigs.FirstOrDefaultAsync(c => c.Key == LastRunKey);
        if (row == null)
            _db.AppConfigs.Add(new AppConfig
            {
                Id = Guid.NewGuid(), Key = LastRunKey, Value = summary, ValueType = "json", IsActive = true,
                Description = "Last admin coin → Pezvo Cash conversion (written by the system)", UpdatedAt = DateTime.UtcNow,
            });
        else { row.Value = summary; row.UpdatedAt = DateTime.UtcNow; }
        await _db.SaveChangesAsync();

        _logger.LogInformation("Coin conversion by {AdminId}: {Count} customers, {Coins} coins → ₹{Rupees}",
            adminId, converted, coinsTotal, rupeesTotal);
        return new CoinConversionResultDto(converted, coinsTotal, rupeesTotal, rules.CoinConversionRate, skipped, failed);
    }

    /// <summary>Converts one customer's remaining coins. Null when there was nothing left to convert.</summary>
    private async Task<(int Coins, decimal Rupees)?> ConvertOneAsync(Guid userId, int rate)
    {
        _db.ChangeTracker.Clear();
        await using var tx = await _db.Database.BeginTransactionAsync();
        var coins = await _db.Users.Where(u => u.Id == userId).Select(u => u.CoinBalance).FirstOrDefaultAsync();
        if (coins <= 0) return null;

        // Claim exactly these coins; a parallel run or a spend in between makes this 0 rows.
        var claimed = await _db.Users
            .Where(u => u.Id == userId && u.CoinBalance == coins)
            .ExecuteUpdateAsync(u => u.SetProperty(x => x.CoinBalance, 0));
        if (claimed == 0) return null;

        var rupees = RewardConfig.CoinsToRupees(coins, rate);
        _db.CoinsLedgers.Add(new CoinsLedger
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            Amount = -coins,
            Type = CoinsType.Redeemed,
            Description = $"Converted to Pezvo Cash · \u20B9{rupees:0}",
        });
        if (rupees > 0)
            await _wallet.AddTransactionAsync(userId, rupees, WalletTxnType.CoinsConverted,
                $"{coins} coins converted to Pezvo Cash");
        await _db.SaveChangesAsync();
        await tx.CommitAsync();
        return (coins, rupees);
    }
}
