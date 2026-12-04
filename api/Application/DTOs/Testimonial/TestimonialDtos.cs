namespace Pezvo.API.Application.DTOs.Testimonial;

public record TestimonialDto(
    Guid Id,
    string Author,
    string? Area,
    string? Service,
    string Quote,
    int Rating,
    string? Source,
    string? SourceUrl,
    bool IsPublished,
    int SortOrder,
    DateTime CreatedAt);

public record UpsertTestimonialRequest(
    string Author,
    string? Area,
    string? Service,
    string Quote,
    int Rating,
    string? Source,
    string? SourceUrl,
    bool IsPublished,
    int SortOrder);

/// <summary>
/// Aggregate shown on the site. Derived from published testimonials only, so the
/// star rating on the website can never exceed what real feedback supports.
/// </summary>
public record TestimonialSummaryDto(int Count, double AverageRating);
