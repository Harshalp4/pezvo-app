namespace Pezvo.API.API.Extensions;

using FirebaseAdmin;
using Google.Apis.Auth.OAuth2;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.ExternalServices;
using Pezvo.API.Infrastructure.Realtime;
using Pezvo.API.Infrastructure.Repositories;

public static class ServiceRegistrationExtensions
{
    public static IServiceCollection AddApplicationServices(this IServiceCollection services, IConfiguration config)
    {
        // Database
        services.AddDbContext<AppDbContext>(options =>
            options.UseNpgsql(ResolveConnectionString(config)));

        // Repositories
        services.AddScoped(typeof(IRepository<>), typeof(Repository<>));
        services.AddScoped<IOrderRepository, OrderRepository>();

        // Services
        services.AddScoped<IAuthService, AuthService>();
        services.AddScoped<IOrderService, OrderService>();
        services.AddScoped<Application.Services.Garments.IGarmentService, Application.Services.Garments.GarmentService>();
        services.AddScoped<ILookupService, LookupService>();
        // Tracked links + attribution. Click IPs are hashed with this secret and the day.
        services.AddScoped(sp => new Application.Services.Marketing.MarketingService(
            sp.GetRequiredService<Infrastructure.Data.AppDbContext>(),
            config["Marketing:IpHashSecret"] ?? config["JwtSettings:Secret"] ?? string.Empty));
        services.AddSingleton(TimeProvider.System);
        services.AddScoped<Application.Services.DeliverySlots.DeliverySlotService>();
        services.AddScoped<Application.Services.DeliverySlots.CustomerOrderExtras>();
        services.AddScoped<Application.Services.DeliverySlots.GarmentsReceivedNotifier>();
        services.AddScoped<Application.Services.OwnerSummary.AttentionService>();
        services.AddScoped<Application.Services.OwnerSummary.DailySummarySender>();
        services.AddScoped<OrderImportService>();
        services.AddScoped<IUserService, UserService>();
        services.AddScoped<IRiderService, RiderService>();
        services.AddScoped<IAdminService, AdminService>();
        services.AddScoped<IRbacService, RbacService>();
        services.AddScoped<Pezvo.API.Application.Authorization.IPermissionResolver, Pezvo.API.Application.Authorization.PermissionResolver>();
        services.AddScoped<ICatalogAdminService, CatalogAdminService>();
        services.AddScoped<Application.Services.CareLevels.CareLevelAdminService>();
        services.AddScoped<ICoinsService, CoinsService>();
        services.AddScoped<IReferralService, ReferralService>();
        services.AddScoped<IOrderAlarmResolver, OrderAlarmResolver>();
        services.AddScoped<OrderControlService>();
        services.AddScoped<INotificationService, NotificationService>();
        services.AddScoped<IPaymentService, RazorpayService>();
        // Singleton: Firestore connection is stateless and expensive to build,
        // so construct it once at startup rather than per-request.
        services.AddSingleton<IFirestoreService, FirestoreService>();
        services.AddScoped<IDailyMessageService, DailyMessageService>();
        services.AddScoped<IRewardsService, RewardsService>();
        services.AddScoped<IWalletService, WalletService>();
        services.AddScoped<Pezvo.API.Application.Services.Rewards.CoinConversionService>();
        services.AddSingleton<IAzureBlobService, AzureBlobService>();

        // SMS / OTP provider — selected via "Sms:Provider" config (Msg91 | JioGateway)
        var smsProvider = config["Sms:Provider"] ?? "Msg91";
        if (string.Equals(smsProvider, "JioGateway", StringComparison.OrdinalIgnoreCase))
            services.AddScoped<ISmsOtpService, JioSmsGatewayService>();
        else
            services.AddScoped<ISmsOtpService, Msg91Service>();

        // Email OTP provider (Resend) — primary login identity is email.
        services.AddScoped<IEmailOtpService, ResendEmailOtpService>();

        // Generic email transport (Resend) — lead alerts and other notifications.
        services.AddScoped<IEmailSender, ResendEmailSender>();

        // AI booking assistant (Anthropic Claude). Key read from AppConfig
        // (secret_anthropic_api_key), never shipped to the apps.
        services.AddScoped<IAiService, AnthropicAiService>();

        // Cost/abuse guard for the AI endpoints (rate limit + global daily cap +
        // input-length guard), with an email allowlist for internal testing.
        services.AddScoped<IAiUsageGuard, AiUsageGuard>();

        // SignalR + realtime push abstraction
        services.AddSignalR();
        services.AddScoped<IRealtimePusher, RealtimePusher>();

        // Firebase (FCM push). Credentials resolve from, in order:
        //   1. Firebase:ServiceAccountJson  — the raw JSON in an env var
        //      (preferred on Render, which has no writable key file), or
        //   2. Firebase:ServiceAccountKeyPath — a key file on disk
        //      (local dev, or a Render "secret file" mount).
        // Skipped entirely when neither is present, so the API still boots.
        var firebaseJson = config["Firebase:ServiceAccountJson"];
        var firebaseKeyPath = config["Firebase:ServiceAccountKeyPath"];
        GoogleCredential? firebaseCredential = null;
        if (!string.IsNullOrWhiteSpace(firebaseJson))
        {
            firebaseCredential = GoogleCredential.FromJson(firebaseJson);
        }
        else if (!string.IsNullOrEmpty(firebaseKeyPath) && File.Exists(firebaseKeyPath))
        {
            firebaseCredential = GoogleCredential.FromFile(firebaseKeyPath);
        }
        if (firebaseCredential != null && FirebaseApp.DefaultInstance == null)
        {
            FirebaseApp.Create(new AppOptions { Credential = firebaseCredential });
        }

        // AutoMapper
        // AutoMapper 15 API. A licence key is optional (without one it only
        // logs a notice); set AutoMapper:LicenseKey in the environment to add it.
        services.AddAutoMapper(
            cfg => cfg.LicenseKey = config["AutoMapper:LicenseKey"],
            typeof(Application.Mappings.MappingProfile).Assembly);

        // Memory Cache
        services.AddMemoryCache();

        return services;
    }

    /// <summary>
    /// ConnectionStrings:DefaultConnection, or a postgres:// URL (Render's
    /// DATABASE_URL), converted to the key=value form Npgsql expects.
    /// </summary>
    public static string? ResolveConnectionString(IConfiguration config)
    {
        var cs = config.GetConnectionString("DefaultConnection");
        if (string.IsNullOrWhiteSpace(cs) || cs.StartsWith("SET_VIA_ENV"))
            cs = config["DATABASE_URL"];
        if (string.IsNullOrWhiteSpace(cs)) return cs;
        if (!cs.StartsWith("postgres://") && !cs.StartsWith("postgresql://")) return cs;

        var uri = new Uri(cs);
        var userInfo = uri.UserInfo.Split(':', 2);
        var b = new Npgsql.NpgsqlConnectionStringBuilder
        {
            Host = uri.Host,
            Port = uri.Port > 0 ? uri.Port : 5432,
            Database = uri.AbsolutePath.TrimStart('/'),
            Username = Uri.UnescapeDataString(userInfo[0]),
            Password = userInfo.Length > 1 ? Uri.UnescapeDataString(userInfo[1]) : null,
        };
        // Render's internal host (no dots) is on the private network; external
        // hosts need TLS.
        if (uri.Host.Contains('.')) b.SslMode = Npgsql.SslMode.Require;
        return b.ConnectionString;
    }
}
