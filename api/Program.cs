using System.Threading.RateLimiting;
using FluentValidation;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Extensions;
using Pezvo.API.API.Middleware;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.Realtime;
using Serilog;

Log.Logger = new LoggerConfiguration()
    .WriteTo.Console()
    .CreateBootstrapLogger();

try
{
    var builder = WebApplication.CreateBuilder(args);

    // Serilog
    builder.Host.UseSerilog((context, config) =>
        config.ReadFrom.Configuration(context.Configuration));

    // Services
    builder.Services.AddApplicationServices(builder.Configuration);
    builder.Services.AddJwtAuthentication(builder.Configuration);
    builder.Services.AddSwaggerWithAuth();

    // Never-miss-a-pickup reminder scheduler (T-30/15/5 + overdue siren + escalate).
    builder.Services.AddHostedService<Pezvo.API.Infrastructure.BackgroundServices.PickupReminderWorker>();

    // "Nobody accepted the pickup" alarm to operators + admins (pickup_escalation_minutes, 0 = off).
    builder.Services.AddHostedService<Pezvo.API.Infrastructure.BackgroundServices.PickupNoAcceptWorker>();

    // Customer win-back nudges — DISABLED by default (customer_nudge_enabled=false);
    // an admin turns it on. Quiet-hours + cooldown + per-tick cap bound every send.
    builder.Services.AddHostedService<Pezvo.API.Infrastructure.BackgroundServices.CustomerNudgeWorker>();

    // Owner's morning summary email (08:00 IST, once per day; daily_summary_email).
    builder.Services.AddHostedService<Pezvo.API.Infrastructure.BackgroundServices.DailySummaryWorker>();

    // "Your friend hasn't ordered yet" reminders to referrers (referral_reminder_days, 0 = off).
    builder.Services.AddHostedService<Pezvo.API.Infrastructure.BackgroundServices.ReferralReminderWorker>();

    // FluentValidation
    builder.Services.AddValidatorsFromAssemblyContaining(typeof(Program));

    // Used by LeadEndpoints to fire the operator alert webhook.
    builder.Services.AddHttpClient();

    // CORS
    builder.Services.AddCors(options =>
    {
        options.AddDefaultPolicy(policy =>
        {
            // Production sets CorsOrigins as a single comma-separated env var
            // (e.g. "https://pezvo-admin.onrender.com"), which fully replaces
            // the dev defaults — avoiding the .NET array-merge-by-index gotcha
            // where setting one env index would leave the other localhost
            // origins in place. Dev falls back to the appsettings.json array.
            var csv = builder.Configuration["CorsOrigins"];
            var origins = !string.IsNullOrWhiteSpace(csv)
                ? csv.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                : (builder.Configuration.GetSection("CorsOrigins").Get<string[]>()
                    ?? ["http://localhost:4200"]);
            policy.WithOrigins(origins)
                .AllowAnyHeader()
                .AllowAnyMethod();
        });
    });

    // Rate Limiting
    builder.Services.AddRateLimiter(options =>
    {
        options.RejectionStatusCode = 429;

        options.AddPolicy("auth", context =>
            RateLimitPartition.GetFixedWindowLimiter(
                context.Connection.RemoteIpAddress?.ToString() ?? "anonymous",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = 10,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = 0
                }));

        // Public, unauthenticated callback form on the marketing site. Tighter
        // than "auth" because there is no OTP step to slow an abuser down.
        options.AddPolicy("leads", context =>
            RateLimitPartition.GetFixedWindowLimiter(
                context.Connection.RemoteIpAddress?.ToString() ?? "anonymous",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = 5,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = 0
                }));

        // Analytics batches: generous (one app batches every ~20 s or on
        // background), but bounded per user/IP so it can't flood the table.
        options.AddPolicy("events", context =>
            RateLimitPartition.GetFixedWindowLimiter(
                context.User?.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value
                    ?? context.Connection.RemoteIpAddress?.ToString()
                    ?? "anonymous",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = 20,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = 0
                }));

        options.AddPolicy("orders", context =>
            RateLimitPartition.GetFixedWindowLimiter(
                context.User?.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value ?? "anonymous",
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = 5,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = 0
                }));

        options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
        {
            var userId = context.User?.FindFirst(System.Security.Claims.ClaimTypes.NameIdentifier)?.Value
                ?? context.Connection.RemoteIpAddress?.ToString()
                ?? "anonymous";

            return RateLimitPartition.GetFixedWindowLimiter(userId,
                _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = 60,
                    Window = TimeSpan.FromMinutes(1),
                    QueueLimit = 0
                });
        });
    });

    // Render (and any proxy in front of us) puts the visitor's IP in
    // X-Forwarded-For. Without this every request looks like it comes from
    // the proxy, so the per-IP rate limits would be one shared bucket.
    builder.Services.Configure<Microsoft.AspNetCore.Builder.ForwardedHeadersOptions>(o =>
    {
        o.ForwardedHeaders = Microsoft.AspNetCore.HttpOverrides.ForwardedHeaders.XForwardedFor
            | Microsoft.AspNetCore.HttpOverrides.ForwardedHeaders.XForwardedProto;
        // Render's proxy addresses are not fixed; only the last hop (the one
        // Render appends) is used, so a client can't spoof its IP.
        o.KnownIPNetworks.Clear();
        o.KnownProxies.Clear();
        o.ForwardLimit = 1;
    });

    var app = builder.Build();

    // Auto-apply pending EF Core migrations on startup
    using (var scope = app.Services.CreateScope())
    {
        var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
        db.Database.Migrate();
        // Refresh tokens used to be stored readable next to their hash; only
        // the hash is needed. Clear the old copies (idempotent, cheap).
        db.Database.ExecuteSqlRaw("UPDATE \"RefreshTokens\" SET \"Token\" = '' WHERE \"Token\" <> ''");
    }

    // Middleware pipeline
    app.UseForwardedHeaders();
    app.UseMiddleware<SecurityHeadersMiddleware>();
    app.UseMiddleware<GlobalExceptionMiddleware>();
    app.UseMiddleware<RequestLoggingMiddleware>();

    // The full API map is for developers only, never public in production.
    if (app.Environment.IsDevelopment())
    {
        app.UseSwagger();
        app.UseSwaggerUI(c => c.SwaggerEndpoint("/swagger/v1/swagger.json", "Pezvo API v1"));
    }

    app.UseCors();
    app.UseAuthentication();
    app.UseAuthorization();
    // Role permissions for EVERY /api/admin route, not only the groups that
    // remember to add the filter (a limited role must not reach wallet
    // credits, gift cards, broadcasts or staff accounts).
    app.UseMiddleware<AdminPermissionMiddleware>();
    app.UseRateLimiter();

    app.MapAllEndpoints();
    app.MapHub<NotificationsHub>("/hubs/notifications");

    Log.Information("Pezvo API starting up");
    app.Run();
}
catch (Exception ex)
{
    Log.Fatal(ex, "Application terminated unexpectedly");
}
finally
{
    Log.CloseAndFlush();
}
