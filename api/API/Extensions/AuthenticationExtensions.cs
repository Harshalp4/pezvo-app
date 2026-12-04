namespace Pezvo.API.API.Extensions;

using System.Security.Claims;
using System.Text;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Pezvo.API.Infrastructure.Data;

public static class AuthenticationExtensions
{
    public static IServiceCollection AddJwtAuthentication(this IServiceCollection services, IConfiguration config)
    {
        var jwtSettings = config.GetSection("JwtSettings");
        var key = Encoding.UTF8.GetBytes(jwtSettings["Secret"]!);

        services.AddAuthentication(options =>
        {
            options.DefaultAuthenticateScheme = JwtBearerDefaults.AuthenticationScheme;
            options.DefaultChallengeScheme = JwtBearerDefaults.AuthenticationScheme;
        })
        .AddJwtBearer(options =>
        {
            options.RequireHttpsMetadata = false;
            options.SaveToken = true;
            options.TokenValidationParameters = new TokenValidationParameters
            {
                ValidateIssuerSigningKey = true,
                IssuerSigningKey = new SymmetricSecurityKey(key),
                ValidateIssuer = true,
                ValidIssuer = jwtSettings["Issuer"],
                ValidateAudience = true,
                ValidAudience = jwtSettings["Audience"],
                ValidateLifetime = true,
                ClockSkew = TimeSpan.Zero
            };

            // SignalR can't set the Authorization header from the browser/Dart
            // client, so the JS/Dart SDKs send the JWT as ?access_token=...
            // Lift it onto the request when the hub path is hit so JwtBearer
            // can validate as normal.
            options.Events = new JwtBearerEvents
            {
                OnMessageReceived = context =>
                {
                    var accessToken = context.Request.Query["access_token"];
                    var path = context.HttpContext.Request.Path;
                    if (!string.IsNullOrEmpty(accessToken)
                        && path.StartsWithSegments("/hubs"))
                    {
                        context.Token = accessToken;
                    }
                    return Task.CompletedTask;
                },

                // Immediate session-kill: reject the token on EVERY authenticated
                // request if the account has since been disabled or soft-deleted,
                // so a still-valid access token can't keep an blocked user in.
                OnTokenValidated = async context =>
                {
                    var sub = context.Principal?.FindFirst(ClaimTypes.NameIdentifier)?.Value;
                    if (!Guid.TryParse(sub, out var uid)) return;
                    var db = context.HttpContext.RequestServices.GetRequiredService<AppDbContext>();
                    var status = await db.Users
                        .Where(u => u.Id == uid)
                        .Select(u => new { u.IsActive, u.IsDeleted })
                        .FirstOrDefaultAsync();
                    if (status == null || !status.IsActive || status.IsDeleted)
                        context.Fail("Account is disabled");
                }
            };
        });

        services.AddAuthorizationBuilder()
            .AddPolicy("AdminOnly", policy => policy.RequireRole("Admin"))
            .AddPolicy("RiderOnly", policy => policy.RequireRole("Rider"))
            // Facility floor endpoints are used by FacilityStaff; Admin is also
            // allowed so back-office/ops can operate the facility console.
            .AddPolicy("FacilityStaffOnly", policy => policy.RequireRole("FacilityStaff", "Admin"))
            // Counter / walk-in order creation is operator-only (Admin allowed
            // for back-office). Plain Riders are excluded.
            .AddPolicy("OperatorOnly", policy => policy.RequireRole("Operator", "Admin"));

        return services;
    }
}
