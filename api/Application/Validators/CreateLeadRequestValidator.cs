namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.Lead;

public class CreateLeadRequestValidator : AbstractValidator<CreateLeadRequest>
{
    public CreateLeadRequestValidator()
    {
        RuleFor(x => x.Name)
            .NotEmpty().WithMessage("Name is required")
            .MaximumLength(100);

        RuleFor(x => x.Phone)
            .NotEmpty().WithMessage("Phone is required")
            .Matches(@"^\d{10}$").WithMessage("Phone must be 10 digits");

        RuleFor(x => x.Pincode)
            .Matches(@"^\d{6}$").WithMessage("Pincode must be 6 digits")
            .When(x => !string.IsNullOrWhiteSpace(x.Pincode));

        RuleFor(x => x.Area).MaximumLength(120).When(x => x.Area != null);
        RuleFor(x => x.Service).MaximumLength(80).When(x => x.Service != null);
        RuleFor(x => x.PreferredSlot).MaximumLength(40).When(x => x.PreferredSlot != null);
        RuleFor(x => x.Notes).MaximumLength(1000).When(x => x.Notes != null);
        RuleFor(x => x.Source).MaximumLength(80).When(x => x.Source != null);
        RuleFor(x => x.Utm).MaximumLength(500).When(x => x.Utm != null);
    }
}
