namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin-only management of campaign promo codes (e.g. "DIWALI50"). Lets the
/// business launch public offers without touching the database. Per-user and
/// total redemption limits are enforced at checkout in OrderService.
/// </summary>
public static class AdminPromoCodeEndpoints
{
    private static string GeneratePersonalCode() =>
        "PR" + Guid.NewGuid().ToString("N")[..6].ToUpperInvariant();

    private static PromoCodeDto ToDto(PromoCode p) => new(
        p.Id, p.Code, p.Title, p.Type.ToString(), p.Value, p.MinOrderAmount,
        p.MaxDiscountAmount, p.MaxTotalRedemptions, p.MaxPerUser, p.TimesRedeemed,
        p.IsActive, p.IsHidden, p.NewCustomersOnly, p.SourceType, p.SourceName,
        p.StartsAt, p.ExpiresAt, p.CreatedAt, p.MarketingChannelId);

    public static RouteGroupBuilder MapAdminPromoCodeEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/coupons")
            .WithTags("Admin Coupons")
            .RequireAuthorization("AdminOnly");

        // Create a campaign promo code.
        group.MapPost("", async (
            CreatePromoCodeRequest request,
            ClaimsPrincipal adminUser,
            AppDbContext db,
            ILogger<Program> logger) =>
        {
            if (string.IsNullOrWhiteSpace(request.Code))
                return Results.BadRequest(ApiResponse.Fail("Code is required"));

            if (!Enum.TryParse<RewardType>(request.Type, true, out var type)
                || (type != RewardType.PercentDiscount && type != RewardType.FlatDiscount))
                return Results.BadRequest(ApiResponse.Fail("Type must be PercentDiscount or FlatDiscount"));

            // 0 is allowed → a tracking-only code (pure attribution, no discount).
            if (request.Value < 0)
                return Results.BadRequest(ApiResponse.Fail("Value cannot be negative"));

            if (type == RewardType.PercentDiscount && request.Value > 100)
                return Results.BadRequest(ApiResponse.Fail("Percentage discount cannot exceed 100"));

            if (request.ExpiresAt <= DateTime.UtcNow)
                return Results.BadRequest(ApiResponse.Fail("Expiry must be in the future"));

            if (request.MaxPerUser < 1)
                return Results.BadRequest(ApiResponse.Fail("Max per user must be at least 1"));

            var code = request.Code.Trim().ToUpperInvariant();

            if (request.MarketingChannelId is Guid chId && !await db.MarketingChannels.AnyAsync(c => c.Id == chId))
                return Results.BadRequest(ApiResponse.Fail("Marketing channel not found"));

            var exists = await db.PromoCodes.AnyAsync(p => p.Code == code);
            if (exists)
                return Results.BadRequest(ApiResponse.Fail($"A promo code '{code}' already exists"));

            var promo = new PromoCode
            {
                Id = Guid.NewGuid(),
                Code = code,
                Title = request.Title?.Trim() ?? string.Empty,
                Type = type,
                Value = request.Value,
                MinOrderAmount = request.MinOrderAmount,
                MaxDiscountAmount = request.MaxDiscountAmount,
                MaxTotalRedemptions = request.MaxTotalRedemptions,
                MaxPerUser = request.MaxPerUser,
                IsActive = request.IsActive,
                IsHidden = request.IsHidden,
                NewCustomersOnly = request.NewCustomersOnly,
                SourceType = string.IsNullOrWhiteSpace(request.SourceType) ? null : request.SourceType.Trim(),
                SourceName = string.IsNullOrWhiteSpace(request.SourceName) ? null : request.SourceName.Trim(),
                MarketingChannelId = request.MarketingChannelId,
                StartsAt = request.StartsAt,
                ExpiresAt = request.ExpiresAt,
                CreatedAt = DateTime.UtcNow,
                CreatedByAdminId = adminUser.GetUserId(),
            };

            db.PromoCodes.Add(promo);
            await db.SaveChangesAsync();
            logger.LogInformation("Admin created promo code {Code}", code);

            return Results.Ok(ApiResponse<PromoCodeDto>.Ok(ToDto(promo)));
        });

        // List all promo codes (most recent first).
        group.MapGet("", async (AppDbContext db) =>
        {
            var promos = await db.PromoCodes
                .OrderByDescending(p => p.CreatedAt)
                .ToListAsync();
            return Results.Ok(ApiResponse<List<PromoCodeDto>>.Ok(promos.Select(ToDto).ToList()));
        });

        // Issue a PERSONAL coupon to a selected set of users. Only those users
        // can redeem it (checkout matches Coupons by code + userId first). Each
        // gets a single-use row. Code auto-generates when blank.
        group.MapPost("/personal", async (
            IssuePersonalCouponRequest request,
            AppDbContext db,
            ILogger<Program> logger) =>
        {
            if (request.UserIds == null || request.UserIds.Count == 0)
                return Results.BadRequest(ApiResponse.Fail("Select at least one user"));

            if (!Enum.TryParse<RewardType>(request.Type, true, out var type)
                || (type != RewardType.PercentDiscount && type != RewardType.FlatDiscount))
                return Results.BadRequest(ApiResponse.Fail("Type must be PercentDiscount or FlatDiscount"));

            if (request.Value <= 0)
                return Results.BadRequest(ApiResponse.Fail("Value must be greater than 0"));
            if (type == RewardType.PercentDiscount && request.Value > 100)
                return Results.BadRequest(ApiResponse.Fail("Percentage discount cannot exceed 100"));
            if (request.ExpiresAt <= DateTime.UtcNow)
                return Results.BadRequest(ApiResponse.Fail("Expiry must be in the future"));

            var code = string.IsNullOrWhiteSpace(request.Code)
                ? GeneratePersonalCode()
                : request.Code.Trim().ToUpperInvariant();

            // Only issue to users that exist and aren't deleted. Skip anyone who
            // already holds an unused coupon with this exact code (idempotent).
            var targetIds = await db.Users
                .Where(u => request.UserIds.Contains(u.Id) && !u.IsDeleted)
                .Select(u => u.Id)
                .ToListAsync();

            var already = await db.Coupons
                .Where(c => c.Code == code && targetIds.Contains(c.UserId) && !c.IsUsed)
                .Select(c => c.UserId)
                .ToListAsync();

            var now = DateTime.UtcNow;
            var issued = 0;
            foreach (var uid in targetIds.Except(already))
            {
                db.Coupons.Add(new Coupon
                {
                    Id = Guid.NewGuid(),
                    UserId = uid,
                    Code = code,
                    Type = type,
                    Value = request.Value,
                    MinOrderAmount = request.MinOrderAmount,
                    Source = "manual",
                    IsUsed = false,
                    ExpiresAt = request.ExpiresAt,
                    CreatedAt = now,
                });
                issued++;
            }
            await db.SaveChangesAsync();
            logger.LogInformation("Admin issued personal coupon {Code} to {Count} users", code, issued);

            return Results.Ok(ApiResponse<object>.Ok(new { code, issued, skipped = targetIds.Count - issued }));
        });

        // Update an existing promo code (edit discount, caps, expiry, source,
        // visibility, eligibility). The Code itself is immutable.
        group.MapPut("/{id:guid}", async (Guid id, UpdatePromoCodeRequest request, AppDbContext db) =>
        {
            var promo = await db.PromoCodes.FindAsync(id);
            if (promo == null)
                return Results.NotFound(ApiResponse.Fail("Promo code not found"));

            if (!Enum.TryParse<RewardType>(request.Type, true, out var type)
                || (type != RewardType.PercentDiscount && type != RewardType.FlatDiscount))
                return Results.BadRequest(ApiResponse.Fail("Type must be PercentDiscount or FlatDiscount"));
            if (request.Value < 0)
                return Results.BadRequest(ApiResponse.Fail("Value cannot be negative"));
            if (type == RewardType.PercentDiscount && request.Value > 100)
                return Results.BadRequest(ApiResponse.Fail("Percentage discount cannot exceed 100"));
            if (request.MaxPerUser < 1)
                return Results.BadRequest(ApiResponse.Fail("Max per user must be at least 1"));

            promo.Title = request.Title?.Trim() ?? string.Empty;
            promo.Type = type;
            promo.Value = request.Value;
            promo.MinOrderAmount = request.MinOrderAmount;
            promo.MaxDiscountAmount = request.MaxDiscountAmount;
            promo.MaxTotalRedemptions = request.MaxTotalRedemptions;
            promo.MaxPerUser = request.MaxPerUser;
            promo.StartsAt = request.StartsAt;
            promo.ExpiresAt = request.ExpiresAt;
            promo.IsHidden = request.IsHidden;
            promo.NewCustomersOnly = request.NewCustomersOnly;
            promo.SourceType = string.IsNullOrWhiteSpace(request.SourceType) ? null : request.SourceType.Trim();
            promo.SourceName = string.IsNullOrWhiteSpace(request.SourceName) ? null : request.SourceName.Trim();
            if (request.MarketingChannelId is Guid chId && !await db.MarketingChannels.AnyAsync(c => c.Id == chId))
                return Results.BadRequest(ApiResponse.Fail("Marketing channel not found"));
            promo.MarketingChannelId = request.MarketingChannelId;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<PromoCodeDto>.Ok(ToDto(promo)));
        });

        // Campaigns report — per-code acquisition + revenue metrics for the
        // influencer/channel dashboard. Reads PromoCodes + PromoRedemptions +
        // Orders + first-touch acquisition on Users.
        group.MapGet("/report", async (AppDbContext db) =>
        {
            // Per-code redemption + order aggregates. Left-join to Orders (a
            // redemption's OrderId is null until the order exists) to sum revenue.
            var redemptionAgg = await (
                from r in db.PromoRedemptions
                join o in db.Orders on r.OrderId equals o.Id into oj
                from o in oj.DefaultIfEmpty()
                group new { r, o } by r.PromoCodeId into g
                select new
                {
                    PromoCodeId = g.Key,
                    Redemptions = g.Count(),
                    Orders = g.Count(x => x.r.OrderId != null),
                    DiscountGiven = g.Sum(x => x.r.DiscountAmount),
                    Revenue = g.Sum(x => x.o != null && !x.o.IsTest ? x.o.TotalAmount : 0m), // test orders earn nothing
                })
                .ToListAsync();

            // First-touch acquisitions per code (how many users were acquired).
            var signupAgg = await db.Users
                .Where(u => u.AcquisitionSourceCode != null && u.AcquisitionSourceCode != "")
                .GroupBy(u => u.AcquisitionSourceCode!)
                .Select(g => new { Code = g.Key, Signups = g.Count() })
                .ToListAsync();
            var signupsByCode = signupAgg.ToDictionary(x => x.Code, x => x.Signups);

            var promos = await db.PromoCodes
                .OrderByDescending(p => p.CreatedAt)
                .ToListAsync();

            var report = promos.Select(p =>
            {
                var agg = redemptionAgg.FirstOrDefault(a => a.PromoCodeId == p.Id);
                signupsByCode.TryGetValue(p.Code, out var signups);
                return new PromoCodeReportDto(
                    p.Id, p.Code, p.Title, p.SourceType, p.SourceName, p.IsHidden,
                    p.NewCustomersOnly, p.IsActive, p.ExpiresAt,
                    signups,
                    agg?.Redemptions ?? 0,
                    agg?.Orders ?? 0,
                    agg?.Revenue ?? 0m,
                    agg?.DiscountGiven ?? 0m,
                    p.MaxTotalRedemptions);
            }).ToList();

            return Results.Ok(ApiResponse<List<PromoCodeReportDto>>.Ok(report));
        });

        // Deactivate a promo code (soft-disable; existing redemptions kept).
        group.MapPatch("/{id:guid}/deactivate", async (Guid id, AppDbContext db) =>
        {
            var promo = await db.PromoCodes.FindAsync(id);
            if (promo == null)
                return Results.NotFound(ApiResponse.Fail("Promo code not found"));

            promo.IsActive = false;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<PromoCodeDto>.Ok(ToDto(promo)));
        });

        // Re-activate a promo code.
        group.MapPatch("/{id:guid}/activate", async (Guid id, AppDbContext db) =>
        {
            var promo = await db.PromoCodes.FindAsync(id);
            if (promo == null)
                return Results.NotFound(ApiResponse.Fail("Promo code not found"));

            promo.IsActive = true;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<PromoCodeDto>.Ok(ToDto(promo)));
        });

        return group;
    }
}
