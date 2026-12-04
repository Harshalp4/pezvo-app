namespace Pezvo.API.API.Endpoints;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Admin management of single-use wallet gift cards. Customers redeem them via
/// POST /api/wallet/gift-cards/redeem (only while gift_cards_enabled = "true").
/// </summary>
public static class AdminGiftCardEndpoints
{
    public static RouteGroupBuilder MapAdminGiftCardEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/gift-cards")
            .WithTags("Admin Gift Cards")
            .RequireAuthorization("AdminOnly");

        group.MapGet("", async (AppDbContext db) =>
        {
            var cards = await db.GiftCards.AsNoTracking()
                .OrderByDescending(g => g.CreatedAt)
                .Take(1000)
                .Select(g => new GiftCardDto(
                    g.Id, g.Code, g.Amount, g.IsActive, g.ExpiresAt, g.Note, g.CreatedAt,
                    g.RedeemedByUserId, g.RedeemedAt,
                    g.RedeemedByUser != null ? g.RedeemedByUser.Name : null,
                    g.RedeemedByUser != null ? g.RedeemedByUser.Email : null))
                .ToListAsync();
            return Results.Ok(ApiResponse<List<GiftCardDto>>.Ok(cards));
        });

        group.MapPost("", async (CreateGiftCardsRequest request, AppDbContext db, ILogger<Program> logger) =>
        {
            if (request.Amount <= 0 || request.Amount > 100000)
                return Results.BadRequest(ApiResponse.Fail("Amount must be between ₹1 and ₹1,00,000"));
            if (request.Count < 1 || request.Count > 200)
                return Results.BadRequest(ApiResponse.Fail("Count must be between 1 and 200"));
            if (request.ExpiresAt != null && request.ExpiresAt <= DateTime.UtcNow)
                return Results.BadRequest(ApiResponse.Fail("Expiry must be in the future"));

            var note = string.IsNullOrWhiteSpace(request.Note) ? null : request.Note.Trim();
            if (note?.Length > 200) note = note[..200];
            var expiresAt = request.ExpiresAt?.ToUniversalTime();

            // Generate unique codes, skipping any that already exist.
            var codes = new HashSet<string>();
            for (var attempt = 0; attempt < 5 && codes.Count < request.Count; attempt++)
            {
                var batch = new HashSet<string>();
                while (batch.Count < (request.Count - codes.Count) * 2)
                    batch.Add(GiftCardCodes.Generate());
                var taken = await db.GiftCards.Where(g => batch.Contains(g.Code)).Select(g => g.Code).ToListAsync();
                foreach (var c in batch.Except(taken).Except(codes))
                {
                    if (codes.Count >= request.Count) break;
                    codes.Add(c);
                }
            }
            if (codes.Count < request.Count)
                return Results.BadRequest(ApiResponse.Fail("Couldn't generate unique codes, please retry"));

            var now = DateTime.UtcNow;
            var cards = codes.Select(c => new GiftCard
            {
                Id = Guid.NewGuid(),
                Code = c,
                Amount = Math.Round(request.Amount, 2),
                IsActive = true,
                ExpiresAt = expiresAt,
                Note = note,
                CreatedAt = now,
            }).ToList();
            db.GiftCards.AddRange(cards);
            await db.SaveChangesAsync();

            logger.LogInformation("Admin generated {Count} gift cards of ₹{Amount}", cards.Count, request.Amount);
            var dtos = cards.Select(g => new GiftCardDto(
                g.Id, g.Code, g.Amount, g.IsActive, g.ExpiresAt, g.Note, g.CreatedAt, null, null, null, null)).ToList();
            return Results.Ok(ApiResponse<List<GiftCardDto>>.Ok(dtos));
        });

        group.MapPatch("/{id:guid}", async (Guid id, UpdateGiftCardRequest request, AppDbContext db) =>
        {
            var card = await db.GiftCards.Include(g => g.RedeemedByUser).FirstOrDefaultAsync(g => g.Id == id);
            if (card == null)
                return Results.NotFound(ApiResponse.Fail("Gift card not found"));

            card.IsActive = request.IsActive;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<GiftCardDto>.Ok(new GiftCardDto(
                card.Id, card.Code, card.Amount, card.IsActive, card.ExpiresAt, card.Note, card.CreatedAt,
                card.RedeemedByUserId, card.RedeemedAt, card.RedeemedByUser?.Name, card.RedeemedByUser?.Email)));
        });

        return group;
    }
}
