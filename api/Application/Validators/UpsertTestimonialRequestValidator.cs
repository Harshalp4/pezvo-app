namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.Testimonial;

public class UpsertTestimonialRequestValidator : AbstractValidator<UpsertTestimonialRequest>
{
    /// <summary>Where a review came from. Stored in this exact spelling.</summary>
    public static readonly string[] Sources = ["Google", "WhatsApp", "In person", "App", "Other"];

    /// <summary>Canonical spelling of a source ("whatsapp" → "WhatsApp"); null when blank or unknown.</summary>
    public static string? CanonicalSource(string? source)
    {
        if (string.IsNullOrWhiteSpace(source)) return null;
        var s = source.Trim();
        return Sources.FirstOrDefault(x => string.Equals(x, s, StringComparison.OrdinalIgnoreCase));
    }

    public UpsertTestimonialRequestValidator()
    {
        RuleFor(x => x.Author)
            .NotEmpty().WithMessage("Author is required")
            .Must(a => a == null || a.Trim().Length <= 80).WithMessage("Author must be 80 characters or fewer");

        RuleFor(x => x.Quote)
            .NotEmpty().WithMessage("Quote is required")
            .Must(q => q == null || q.Trim().Length <= 600).WithMessage("Quote must be 600 characters or fewer");

        RuleFor(x => x.Rating)
            .InclusiveBetween(1, 5).WithMessage("Rating must be between 1 and 5");

        RuleFor(x => x.Area)
            .Must(a => a!.Trim().Length <= 80).WithMessage("Area must be 80 characters or fewer")
            .When(x => x.Area != null);
        RuleFor(x => x.Service)
            .Must(s => s!.Trim().Length <= 80).WithMessage("Service must be 80 characters or fewer")
            .When(x => x.Service != null);

        RuleFor(x => x.Source)
            .Must(s => CanonicalSource(s) != null)
            .WithMessage("Source must be one of: " + string.Join(", ", Sources))
            .When(x => !string.IsNullOrWhiteSpace(x.Source));

        RuleFor(x => x.SourceUrl)
            .Must(u => u!.Trim().Length <= 500).WithMessage("Source link is too long")
            .Must(BeHttpsUrl).WithMessage("Source link must start with https://")
            .When(x => !string.IsNullOrWhiteSpace(x.SourceUrl));

        RuleFor(x => x.SortOrder).GreaterThanOrEqualTo(0);
    }

    private static bool BeHttpsUrl(string? url) =>
        Uri.TryCreate(url?.Trim(), UriKind.Absolute, out var u)
        && u.Scheme == Uri.UriSchemeHttps
        && !string.IsNullOrEmpty(u.Host);
}
