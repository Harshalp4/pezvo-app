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
            options.UseNpgsql(config.GetConnectionString("DefaultConnection")));

        // Repositories
        services.AddScoped(typeof(IRepository<>), typeof(Repository<>));
        services.AddScoped<IOrderRepository, OrderRepository>();

        // Services
        services.AddScoped<IAuthService, AuthService>();
        services.AddScoped<IOrderService, OrderService>();
        services.AddScoped<OrderImportService>();
        services.AddScoped<IUserService, UserService>();
        services.AddScoped<IRiderService, RiderService>();
        services.AddScoped<IAdminService, AdminService>();
        services.AddScoped<IRbacService, RbacService>();
        services.AddScoped<ICatalogAdminService, CatalogAdminService>();
        services.AddScoped<ICoinsService, CoinsService>();
        services.AddScoped<IReferralService, ReferralService>();
        services.AddScoped<INotificationService, NotificationService>();
        services.AddScoped<IPaymentService, RazorpayService>();
        // Singleton: Firestore connection is stateless and expensive to build,
        // so construct it once at startup rather than per-request.
        services.AddSingleton<IFirestoreService, FirestoreService>();
        services.AddScoped<IDailyMessageService, DailyMessageService>();
        services.AddScoped<IRewardsService, RewardsService>();
        services.AddScoped<IWalletService, WalletService>();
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
        services.AddAutoMapper(typeof(Application.Mappings.MappingProfile).Assembly);

        // Memory Cache
        services.AddMemoryCache();

        return services;
    }
}
