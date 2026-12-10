namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.Referral;

public class ApplyReferralRequestValidator : AbstractValidator<ApplyReferralRequest>
{
    public ApplyReferralRequestValidator()
    {
        // Spaces around a pasted code are trimmed by the service, so the length
        // check looks at the trimmed code.
        RuleFor(x => (x.ReferralCode ?? string.Empty).Trim())
            .NotEmpty().WithMessage("Enter a referral code")
            .Length(8).WithMessage("Referral code must be 8 characters")
            .OverridePropertyName("ReferralCode");
    }
}
