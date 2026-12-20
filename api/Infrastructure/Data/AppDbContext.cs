namespace Pezvo.API.Infrastructure.Data;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Entities;

public class AppDbContext : DbContext
{
    public AppDbContext(DbContextOptions<AppDbContext> options) : base(options) { }

    public DbSet<User> Users => Set<User>();
    public DbSet<Address> Addresses => Set<Address>();
    public DbSet<Service> Services => Set<Service>();
    public DbSet<GarmentType> GarmentTypes => Set<GarmentType>();
    public DbSet<PickupSlot> PickupSlots => Set<PickupSlot>();
    public DbSet<Order> Orders => Set<Order>();
    public DbSet<OrderItem> OrderItems => Set<OrderItem>();
    public DbSet<OrderAssignment> OrderAssignments => Set<OrderAssignment>();
    public DbSet<Rider> Riders => Set<Rider>();
    public DbSet<CoinsLedger> CoinsLedgers => Set<CoinsLedger>();
    public DbSet<Referral> Referrals => Set<Referral>();
    public DbSet<Notification> Notifications => Set<Notification>();
    public DbSet<DailyMessage> DailyMessages => Set<DailyMessage>();
    public DbSet<StudentVerification> StudentVerifications => Set<StudentVerification>();
    public DbSet<UserDiscount> UserDiscounts => Set<UserDiscount>();
    public DbSet<StoreLocation> StoreLocations => Set<StoreLocation>();
    public DbSet<RefreshToken> RefreshTokens => Set<RefreshToken>();
    public DbSet<ServiceTreatment> ServiceTreatments => Set<ServiceTreatment>();
    public DbSet<GarmentTypeTreatmentPrice> GarmentTypeTreatmentPrices => Set<GarmentTypeTreatmentPrice>();
    public DbSet<AppConfig> AppConfigs => Set<AppConfig>();
    public DbSet<ServiceZone> ServiceZones => Set<ServiceZone>();
    public DbSet<Expense> Expenses => Set<Expense>();
    public DbSet<RiderPayout> RiderPayouts => Set<RiderPayout>();
    public DbSet<AppErrorLog> AppErrorLogs => Set<AppErrorLog>();
    public DbSet<Coupon> Coupons => Set<Coupon>();
    public DbSet<SpinReward> SpinRewards => Set<SpinReward>();
    public DbSet<ScratchCard> ScratchCards => Set<ScratchCard>();
    public DbSet<WalletTransaction> WalletTransactions => Set<WalletTransaction>();
    public DbSet<UserStreak> UserStreaks => Set<UserStreak>();
    public DbSet<Banner> Banners => Set<Banner>();
    public DbSet<BannerDailyStat> BannerDailyStats => Set<BannerDailyStat>();
    public DbSet<OfferRibbon> OfferRibbons => Set<OfferRibbon>();
    public DbSet<GamePlay> GamePlays => Set<GamePlay>();
    public DbSet<PromoCode> PromoCodes => Set<PromoCode>();
    public DbSet<PromoRedemption> PromoRedemptions => Set<PromoRedemption>();
    public DbSet<AppInstallation> AppInstallations => Set<AppInstallation>();
    public DbSet<Lead> Leads => Set<Lead>();
    public DbSet<Testimonial> Testimonials => Set<Testimonial>();
    public DbSet<AppEvent> AppEvents => Set<AppEvent>();
    public DbSet<DeviceToken> DeviceTokens => Set<DeviceToken>();
    public DbSet<GiftCard> GiftCards => Set<GiftCard>();
    public DbSet<GarmentPiece> GarmentPieces => Set<GarmentPiece>();
    public DbSet<PieceEvent> PieceEvents => Set<PieceEvent>();
    public DbSet<IntakeDiscrepancy> IntakeDiscrepancies => Set<IntakeDiscrepancy>();
    public DbSet<MarketingChannel> MarketingChannels => Set<MarketingChannel>();
    public DbSet<MarketingSpend> MarketingSpends => Set<MarketingSpend>();
    public DbSet<MarketingClick> MarketingClicks => Set<MarketingClick>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);

        modelBuilder.HasSequence<int>("OrderNumberSequence").StartsAt(1).IncrementsBy(1);

        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }

    public override async Task<int> SaveChangesAsync(CancellationToken cancellationToken = default)
    {
        await SyncDeviceTokensAsync(cancellationToken);

        var entries = ChangeTracker.Entries()
            .Where(e => e.State == EntityState.Modified);

        foreach (var entry in entries)
        {
            var updatedAtProp = entry.Properties.FirstOrDefault(p => p.Metadata.Name == "UpdatedAt");
            if (updatedAtProp != null)
                updatedAtProp.CurrentValue = DateTime.UtcNow;
        }

        return await base.SaveChangesAsync(cancellationToken);
    }

    /// Every place that saves User.FcmToken (logins, PATCH /me/fcm-token,
    /// logout, account delete) also keeps the per-device list in step, so a
    /// person signed in on phone and web gets pushes on both.
    private async Task SyncDeviceTokensAsync(CancellationToken ct)
    {
        var users = ChangeTracker.Entries<User>()
            .Where(e => e.State is EntityState.Added or EntityState.Modified)
            .ToList();
        foreach (var e in users)
        {
            var prop = e.Property(u => u.FcmToken);
            var newToken = string.IsNullOrWhiteSpace(e.Entity.FcmToken) ? null : e.Entity.FcmToken.Trim();
            var oldToken = e.State == EntityState.Modified ? prop.OriginalValue : null;

            // Account switched off or deleted: forget all its devices.
            if (e.State == EntityState.Modified && !e.Entity.IsActive)
            {
                var all = await DeviceTokens.Where(d => d.UserId == e.Entity.Id).ToListAsync(ct);
                DeviceTokens.RemoveRange(all);
                continue;
            }
            if (e.State == EntityState.Modified && !prop.IsModified) continue;

            // Signed out. Logout revokes every refresh token for the account
            // (all devices end up signed out), so stop pushing to all of them.
            if (newToken == null && !string.IsNullOrWhiteSpace(oldToken))
            {
                var gone = await DeviceTokens.Where(d => d.UserId == e.Entity.Id).ToListAsync(ct);
                DeviceTokens.RemoveRange(gone);
                continue;
            }
            if (newToken == null) continue;

            var row = DeviceTokens.Local.FirstOrDefault(d => d.Token == newToken)
                      ?? await DeviceTokens.FirstOrDefaultAsync(d => d.Token == newToken, ct);
            if (row == null)
                DeviceTokens.Add(new DeviceToken { Id = Guid.NewGuid(), UserId = e.Entity.Id, Token = newToken });
            else
            {
                row.UserId = e.Entity.Id; // same phone, different account → moves over
                row.UpdatedAt = DateTime.UtcNow;
            }
        }
    }
}
