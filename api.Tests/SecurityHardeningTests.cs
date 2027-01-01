namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.ExternalServices;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Admin pages that used to fall through to the settings permission.</summary>
public class AdminPermissionMapTests
{
    [Theory]
    [InlineData("GET", "/api/admin/users", "customers.view")]
    [InlineData("PUT", "/api/admin/users/0b9c/block", "customers.manage")]
    [InlineData("POST", "/api/admin/users/0b9c/wallet", "settings.manage")]
    [InlineData("GET", "/api/admin/gift-cards", "coupons.view")]
    [InlineData("POST", "/api/admin/gift-cards", "coupons.manage")]
    [InlineData("GET", "/api/admin/leads", "customers.view")]
    [InlineData("GET", "/api/admin/insights/referrals", "dashboard.view")]
    [InlineData("GET", "/api/admin/analytics/sources", "marketing.view")]
    [InlineData("DELETE", "/api/admin/service-zones/0b9c", "zones.manage")]
    public void Admin_paths_map_to_their_permission(string method, string path, string expected) =>
        Assert.Equal(expected, Permissions.RequiredFor(method, path));
}

/// <summary>Money and reward races against a real Postgres database.</summary>
[Collection("pg")]
public class SecurityRaceTests
{
    private readonly PostgresFixture _pg;
    public SecurityRaceTests(PostgresFixture pg) => _pg = pg;

    [Fact]
    public async Task Parallel_wallet_payments_can_not_spend_the_same_cash_twice()
    {
        var user = await NewUserAsync(walletBalance: 100m);

        async Task<bool> Pay()
        {
            await using var db = _pg.NewContext();
            try
            {
                await new WalletService(db, NullLogger<WalletService>.Instance)
                    .AddTransactionAsync(user, -80m, WalletTxnType.OrderPayment, "race test");
                await db.SaveChangesAsync();
                return true;
            }
            catch (InvalidOperationException) { return false; }
        }

        var results = await Task.WhenAll(Enumerable.Range(0, 4).Select(_ => Task.Run(Pay)));

        Assert.Equal(1, results.Count(ok => ok));
        await using var check = _pg.NewContext();
        Assert.Equal(20m, await check.Users.Where(u => u.Id == user).Select(u => u.WalletBalance).SingleAsync());
        Assert.Equal(1, await check.WalletTransactions.CountAsync(t => t.UserId == user));
    }

    [Fact]
    public async Task Credits_still_add_and_a_later_save_keeps_the_new_balance()
    {
        var user = await NewUserAsync(walletBalance: 10m);
        await using (var db = _pg.NewContext())
        {
            var wallet = new WalletService(db, NullLogger<WalletService>.Instance);
            var tracked = await db.Users.SingleAsync(u => u.Id == user);
            await wallet.AddTransactionAsync(user, 15m, WalletTxnType.Game, "credit");
            tracked.Name = "Renamed";               // unrelated change saved later
            await db.SaveChangesAsync();
            Assert.Equal(25m, tracked.WalletBalance);
        }
        await using var check = _pg.NewContext();
        var u = await check.Users.SingleAsync(x => x.Id == user);
        Assert.Equal(25m, u.WalletBalance);
        Assert.Equal("Renamed", u.Name);
    }

    [Fact]
    public async Task Parallel_spins_give_only_one_spin_a_day()
    {
        var user = await NewUserAsync();

        async Task Spin()
        {
            await using var db = _pg.NewContext();
            await Rewards(db).SpinAsync(user);
        }

        await Task.WhenAll(Enumerable.Range(0, 5).Select(_ => Task.Run(Spin)));

        await using var check = _pg.NewContext();
        Assert.Equal(1, await check.SpinRewards.CountAsync(s => s.UserId == user));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("your_razorpay_webhook_secret")]
    public async Task Webhook_is_refused_while_the_secret_is_not_set(string? secret)
    {
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["RazorpaySettings:WebhookSecret"] = secret })
            .Build();
        await using var db = _pg.NewContext();
        var svc = new RazorpayService(db, config, new RecordingNotifications(), null!,
            NullLogger<RazorpayService>.Instance);

        // A payload "signed" with the public placeholder must not be trusted.
        var payload = "{\"event\":\"payment.captured\"}";
        using var h = new System.Security.Cryptography.HMACSHA256(
            System.Text.Encoding.UTF8.GetBytes("your_razorpay_webhook_secret"));
        var sig = Convert.ToHexString(h.ComputeHash(System.Text.Encoding.UTF8.GetBytes(payload))).ToLowerInvariant();

        var result = await svc.HandleWebhookAsync(payload, sig);
        Assert.False(result.IsSuccess);
    }

    [Fact]
    public async Task Five_wrong_email_codes_burn_the_code()
    {
        var email = $"sec-{Guid.NewGuid():N}@pezvo.test";
        const string code = "246813"; // throwaway value for this test only
        await _pg.SetConfigAsync($"test_otp:{email}", code);
        var config = new ConfigurationBuilder()
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Email:EnableTestAccounts"] = "true" })
            .Build();
        var cache = new Microsoft.Extensions.Caching.Memory.MemoryCache(
            new Microsoft.Extensions.Caching.Memory.MemoryCacheOptions());
        await using var db = _pg.NewContext();
        var otp = new ResendEmailOtpService(config, cache, db, NullLogger<ResendEmailOtpService>.Instance);

        // A right code after a couple of typos still works.
        Assert.True((await otp.SendOtpAsync(email)).Success);
        Assert.False((await otp.VerifyOtpAsync(email, "000000")).Success);
        Assert.False((await otp.VerifyOtpAsync(email, "000001")).Success);
        Assert.True((await otp.VerifyOtpAsync(email, code)).Success);

        // Five wrong guesses and even the right code is refused.
        Assert.True((await otp.SendOtpAsync(email)).Success);
        for (var i = 0; i < 5; i++)
            Assert.False((await otp.VerifyOtpAsync(email, $"10000{i}")).Success);
        Assert.False((await otp.VerifyOtpAsync(email, code)).Success);
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private static RewardsService Rewards(AppDbContext db)
    {
        var wallet = new WalletService(db, NullLogger<WalletService>.Instance);
        var referrals = new ReferralService(
            new Repository<User>(db), new Repository<Referral>(db), new Repository<CoinsLedger>(db),
            db, new RecordingNotifications(), wallet, NullLogger<ReferralService>.Instance);
        return new RewardsService(db, wallet, NullLogger<RewardsService>.Instance, referrals);
    }

    private async Task<Guid> NewUserAsync(decimal walletBalance = 0m)
    {
        await using var db = _pg.NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        db.Users.Add(new User
        {
            Id = u, FirebaseUid = "sec-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Sec " + tag[..4], ReferralCode = tag[..8].ToUpperInvariant(), WalletBalance = walletBalance,
        });
        await db.SaveChangesAsync();
        return u;
    }
}

/// <summary>The central admin permission check for every /api/admin group.</summary>
public class AdminPermissionMiddlewareTests
{
    private static async Task<int> Run(string method, string path, string role, params string[] perms)
    {
        var claims = new List<System.Security.Claims.Claim> { new(System.Security.Claims.ClaimTypes.Role, role) };
        claims.AddRange(perms.Select(p => new System.Security.Claims.Claim("perm", p)));
        var http = new Microsoft.AspNetCore.Http.DefaultHttpContext
        {
            User = new System.Security.Claims.ClaimsPrincipal(new System.Security.Claims.ClaimsIdentity(claims, "test")),
        };
        http.Request.Method = method;
        http.Request.Path = path;
        http.Response.Body = new MemoryStream();
        var reached = false;
        await new Pezvo.API.API.Middleware.AdminPermissionMiddleware(_ => { reached = true; return Task.CompletedTask; })
            .InvokeAsync(http);
        return reached ? 200 : http.Response.StatusCode;
    }

    [Fact]
    public async Task Limited_staff_are_refused_outside_their_permissions()
    {
        Assert.Equal(403, await Run("GET", "/api/admin/gift-cards", "Admin", "orders.view"));
        Assert.Equal(403, await Run("POST", "/api/admin/users/0b9c/wallet", "Admin", "customers.manage"));
        Assert.Equal(200, await Run("GET", "/api/admin/gift-cards", "Admin", "coupons.view"));
        Assert.Equal(200, await Run("DELETE", "/api/admin/service-zones/1", "Admin", "*"));
        Assert.Equal(200, await Run("GET", "/api/admin/me/permissions", "Admin"));
        // Not an admin token: left to the endpoint's own 401/403.
        Assert.Equal(200, await Run("GET", "/api/admin/gift-cards", "Customer"));
        Assert.Equal(200, await Run("OPTIONS", "/api/admin/gift-cards", "Admin"));
    }
}
