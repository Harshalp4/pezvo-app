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
    public DbSet<GiftCard> GiftCards => Set<GiftCard>();
    public DbSet<GarmentPiece> GarmentPieces => Set<GarmentPiece>();
    public DbSet<PieceEvent> PieceEvents => Set<PieceEvent>();
    public DbSet<IntakeDiscrepancy> IntakeDiscrepancies => Set<IntakeDiscrepancy>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);

        modelBuilder.HasSequence<int>("OrderNumberSequence").StartsAt(1).IncrementsBy(1);

        modelBuilder.ApplyConfigurationsFromAssembly(typeof(AppDbContext).Assembly);
    }

    public override async Task<int> SaveChangesAsync(CancellationToken cancellationToken = default)
    {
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
}
