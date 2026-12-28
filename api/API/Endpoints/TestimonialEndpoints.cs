namespace Pezvo.API.API.Endpoints;

using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Testimonial;
using Pezvo.API.Application.Validators;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Infrastructure.Data;

public static class TestimonialEndpoints
{
    /// <summary>
    /// Public read for the marketing site. Returns published testimonials only,
    /// plus a summary whose average is computed from those same rows — so the
    /// star rating the website prints is always backed by real feedback.
    /// </summary>
    public static RouteGroupBuilder MapTestimonialEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/testimonials").WithTags("Testimonials");

        group.MapGet("/", async (AppDbContext db) =>
        {
            var items = await db.Testimonials
                .Where(t => t.IsPublished)
                .OrderBy(t => t.SortOrder)
                .ThenByDescending(t => t.CreatedAt)
                .Select(t => new TestimonialDto(
                    t.Id, t.Author, t.Area, t.Service, t.Quote, t.Rating,
                    t.Source, t.SourceUrl, t.IsPublished, t.SortOrder, t.CreatedAt))
                .ToListAsync();

            return Results.Ok(ApiResponse<List<TestimonialDto>>.Ok(items));
        });

        group.MapGet("/summary", async (AppDbContext db) =>
        {
            var published = db.Testimonials.Where(t => t.IsPublished);
            var count = await published.CountAsync();
            var avg = count == 0 ? 0 : await published.AverageAsync(t => (double)t.Rating);

            return Results.Ok(ApiResponse<TestimonialSummaryDto>.Ok(
                new TestimonialSummaryDto(count, Math.Round(avg, 1))));
        });

        return group;
    }

    /// <summary>
    /// Admin → Marketing → Customer reviews. Real reviews only: nothing is seeded.
    /// Reads need marketing.view, changes need marketing.manage (RbacEndpointFilter).
    /// Handlers are public statics so tests can call them against a real database.
    /// </summary>
    public static RouteGroupBuilder MapAdminTestimonialEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/testimonials")
            .WithTags("Admin Testimonials")
            .RequireAuthorization("AdminOnly")
            .AddEndpointFilter(RbacEndpointFilter.Enforce);

        group.MapGet("/", (bool? published, AppDbContext db) => ListAsync(published, db));
        group.MapPost("/", (UpsertTestimonialRequest req, IValidator<UpsertTestimonialRequest> v, AppDbContext db) =>
            CreateAsync(req, v, db));
        group.MapPut("/{id:guid}", (Guid id, UpsertTestimonialRequest req, IValidator<UpsertTestimonialRequest> v, AppDbContext db) =>
            UpdateAsync(id, req, v, db));
        group.MapPatch("/{id:guid}/published", (Guid id, SetTestimonialPublishedRequest req, AppDbContext db) =>
            SetPublishedAsync(id, req, db));
        group.MapPost("/{id:guid}/move", (Guid id, MoveTestimonialRequest req, AppDbContext db) =>
            MoveAsync(id, req, db));
        group.MapDelete("/{id:guid}", (Guid id, AppDbContext db) => DeleteAsync(id, db));

        return group;
    }

    private static IQueryable<Testimonial> Ordered(IQueryable<Testimonial> q) =>
        q.OrderBy(t => t.SortOrder).ThenByDescending(t => t.CreatedAt);

    private static TestimonialDto ToDto(Testimonial t) => new(
        t.Id, t.Author, t.Area, t.Service, t.Quote, t.Rating,
        t.Source, t.SourceUrl, t.IsPublished, t.SortOrder, t.CreatedAt);

    private static string? Clean(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();

    private static IResult Invalid(FluentValidation.Results.ValidationResult v) =>
        Results.BadRequest(ApiResponse.Fail("Please check the details",
            v.Errors.Select(e => e.ErrorMessage).ToList()));

    private static IResult Missing() => Results.NotFound(ApiResponse.Fail("Review not found"));

    private static void Apply(Testimonial t, UpsertTestimonialRequest req)
    {
        t.Author = req.Author.Trim();
        t.Area = Clean(req.Area);
        t.Service = Clean(req.Service);
        t.Quote = req.Quote.Trim();
        t.Rating = req.Rating;
        t.Source = UpsertTestimonialRequestValidator.CanonicalSource(req.Source);
        t.SourceUrl = Clean(req.SourceUrl);
        t.IsPublished = req.IsPublished;
    }

    public static async Task<IResult> ListAsync(bool? published, AppDbContext db)
    {
        var query = db.Testimonials.AsQueryable();
        if (published.HasValue) query = query.Where(t => t.IsPublished == published.Value);
        var items = (await Ordered(query).ToListAsync()).Select(ToDto).ToList();
        return Results.Ok(ApiResponse<List<TestimonialDto>>.Ok(items));
    }

    public static async Task<IResult> CreateAsync(
        UpsertTestimonialRequest req, IValidator<UpsertTestimonialRequest> validator, AppDbContext db)
    {
        var validation = await validator.ValidateAsync(req);
        if (!validation.IsValid) return Invalid(validation);

        var t = new Testimonial();
        Apply(t, req);
        // 0 (the form default) means "add at the end of the list".
        t.SortOrder = req.SortOrder > 0
            ? req.SortOrder
            : (await db.Testimonials.MaxAsync(x => (int?)x.SortOrder) ?? 0) + 1;

        db.Testimonials.Add(t);
        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse<TestimonialDto>.Ok(ToDto(t), "Review added"));
    }

    public static async Task<IResult> UpdateAsync(
        Guid id, UpsertTestimonialRequest req, IValidator<UpsertTestimonialRequest> validator, AppDbContext db)
    {
        var validation = await validator.ValidateAsync(req);
        if (!validation.IsValid) return Invalid(validation);

        var t = await db.Testimonials.FindAsync(id);
        if (t == null) return Missing();

        Apply(t, req);
        if (req.SortOrder > 0) t.SortOrder = req.SortOrder;
        t.UpdatedAt = DateTime.UtcNow;

        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse<TestimonialDto>.Ok(ToDto(t), "Review updated"));
    }

    public static async Task<IResult> SetPublishedAsync(Guid id, SetTestimonialPublishedRequest req, AppDbContext db)
    {
        var t = await db.Testimonials.FindAsync(id);
        if (t == null) return Missing();

        t.IsPublished = req.IsPublished;
        t.UpdatedAt = DateTime.UtcNow;
        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse<TestimonialDto>.Ok(ToDto(t),
            req.IsPublished ? "Review published" : "Review hidden"));
    }

    /// <summary>
    /// Swap a review with its neighbour ("up" or "down"). The whole list is
    /// renumbered 1..n first, so duplicate or gapped sort orders never stall a move.
    /// </summary>
    public static async Task<IResult> MoveAsync(Guid id, MoveTestimonialRequest req, AppDbContext db)
    {
        var dir = req.Direction?.Trim().ToLowerInvariant();
        if (dir != "up" && dir != "down")
            return Results.BadRequest(ApiResponse.Fail("Direction must be up or down"));

        var all = await Ordered(db.Testimonials).ToListAsync();
        var idx = all.FindIndex(t => t.Id == id);
        if (idx < 0) return Missing();

        var target = dir == "up" ? idx - 1 : idx + 1;
        if (target >= 0 && target < all.Count)
            (all[idx], all[target]) = (all[target], all[idx]);

        var now = DateTime.UtcNow;
        for (var i = 0; i < all.Count; i++)
        {
            if (all[i].SortOrder == i + 1) continue;
            all[i].SortOrder = i + 1;
            all[i].UpdatedAt = now;
        }

        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse<List<TestimonialDto>>.Ok(all.Select(ToDto).ToList()));
    }

    public static async Task<IResult> DeleteAsync(Guid id, AppDbContext db)
    {
        var t = await db.Testimonials.FindAsync(id);
        if (t == null) return Missing();

        db.Testimonials.Remove(t);
        await db.SaveChangesAsync();
        return Results.Ok(ApiResponse.Ok("Review deleted"));
    }
}
