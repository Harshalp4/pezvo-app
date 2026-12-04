namespace Pezvo.API.API.Endpoints;

using FluentValidation;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Testimonial;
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

    public static RouteGroupBuilder MapAdminTestimonialEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin/testimonials")
            .WithTags("Admin Testimonials")
            .RequireAuthorization("AdminOnly");

        group.MapGet("/", async (bool? published, AppDbContext db) =>
        {
            var query = db.Testimonials.AsQueryable();
            if (published.HasValue) query = query.Where(t => t.IsPublished == published.Value);

            var items = await query
                .OrderBy(t => t.SortOrder)
                .ThenByDescending(t => t.CreatedAt)
                .Select(t => new TestimonialDto(
                    t.Id, t.Author, t.Area, t.Service, t.Quote, t.Rating,
                    t.Source, t.SourceUrl, t.IsPublished, t.SortOrder, t.CreatedAt))
                .ToListAsync();

            return Results.Ok(ApiResponse<List<TestimonialDto>>.Ok(items));
        });

        group.MapPost("/", async (
            UpsertTestimonialRequest req,
            IValidator<UpsertTestimonialRequest> validator,
            AppDbContext db) =>
        {
            var validation = await validator.ValidateAsync(req);
            if (!validation.IsValid)
                return Results.BadRequest(ApiResponse.Fail("Please check the details",
                    validation.Errors.Select(e => e.ErrorMessage).ToList()));

            var t = new Testimonial
            {
                Author = req.Author.Trim(),
                Area = req.Area?.Trim(),
                Service = req.Service?.Trim(),
                Quote = req.Quote.Trim(),
                Rating = req.Rating,
                Source = req.Source?.Trim(),
                SourceUrl = req.SourceUrl?.Trim(),
                IsPublished = req.IsPublished,
                SortOrder = req.SortOrder,
            };

            db.Testimonials.Add(t);
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { t.Id }));
        });

        group.MapPut("/{id:guid}", async (
            Guid id,
            UpsertTestimonialRequest req,
            IValidator<UpsertTestimonialRequest> validator,
            AppDbContext db) =>
        {
            var validation = await validator.ValidateAsync(req);
            if (!validation.IsValid)
                return Results.BadRequest(ApiResponse.Fail("Please check the details",
                    validation.Errors.Select(e => e.ErrorMessage).ToList()));

            var t = await db.Testimonials.FindAsync(id);
            if (t == null) return Results.NotFound(ApiResponse.Fail("Testimonial not found"));

            t.Author = req.Author.Trim();
            t.Area = req.Area?.Trim();
            t.Service = req.Service?.Trim();
            t.Quote = req.Quote.Trim();
            t.Rating = req.Rating;
            t.Source = req.Source?.Trim();
            t.SourceUrl = req.SourceUrl?.Trim();
            t.IsPublished = req.IsPublished;
            t.SortOrder = req.SortOrder;
            t.UpdatedAt = DateTime.UtcNow;

            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse.Ok("Testimonial updated"));
        });

        group.MapDelete("/{id:guid}", async (Guid id, AppDbContext db) =>
        {
            var t = await db.Testimonials.FindAsync(id);
            if (t == null) return Results.NotFound(ApiResponse.Fail("Testimonial not found"));

            db.Testimonials.Remove(t);
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse.Ok("Testimonial deleted"));
        });

        return group;
    }
}
