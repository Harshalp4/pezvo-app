namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.User;

public class UpdateProfileRequestValidator : AbstractValidator<UpdateProfileRequest>
{
    public UpdateProfileRequestValidator()
    {
        RuleFor(x => x.Name).MaximumLength(100).When(x => x.Name != null);
        RuleFor(x => x.Email).EmailAddress().When(x => x.Email != null);

        // Gender is optional, but if supplied it must be one of the known values
        // the app offers so we never persist free-form text.
        RuleFor(x => x.Gender)
            .Must(g => AllowedGenders.Contains(g!))
            .WithMessage("Gender must be one of: Male, Female, Other, PreferNotToSay")
            .When(x => x.Gender != null);

        // Date of birth is optional, but if supplied it must be a past date and
        // reflect a plausible age (>= 13 years old, not in the future).
        RuleFor(x => x.DateOfBirth)
            .Must(dob => dob!.Value < DateOnly.FromDateTime(DateTime.UtcNow))
            .WithMessage("Date of birth must be in the past")
            .Must(dob => dob!.Value <= DateOnly.FromDateTime(DateTime.UtcNow).AddYears(-13))
            .WithMessage("You must be at least 13 years old")
            .When(x => x.DateOfBirth != null);
    }

    private static readonly string[] AllowedGenders =
        { "Male", "Female", "Other", "PreferNotToSay" };
}
