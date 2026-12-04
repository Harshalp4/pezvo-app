namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.Testimonial;

public class UpsertTestimonialRequestValidator : AbstractValidator<UpsertTestimonialRequest>
{
    public UpsertTestimonialRequestValidator()
    {
        RuleFor(x => x.Author)
            .NotEmpty().WithMessage("Author is required")
            .MaximumLength(80);

        RuleFor(x => x.Quote)
            .NotEmpty().WithMessage("Quote is required")
            .MaximumLength(600);

        RuleFor(x => x.Rating)
            .InclusiveBetween(1, 5).WithMessage("Rating must be between 1 and 5");

        RuleFor(x => x.Area).MaximumLength(80).When(x => x.Area != null);
        RuleFor(x => x.Service).MaximumLength(80).When(x => x.Service != null);
        RuleFor(x => x.Source).MaximumLength(40).When(x => x.Source != null);
        RuleFor(x => x.SourceUrl).MaximumLength(500).When(x => x.SourceUrl != null);
    }
}
