namespace Pezvo.API.Application.Validators;

using FluentValidation;
using Pezvo.API.Application.DTOs.Order;

public class CreateOrderRequestValidator : AbstractValidator<CreateOrderRequest>
{
    public CreateOrderRequestValidator()
    {
        RuleFor(x => x.AddressId).NotEmpty();
        // Items may be empty when the customer chose "skip count" — the
        // rider/facility will add items at pickup. Per-item rules still
        // apply when items are present.
        RuleForEach(x => x.Items).ChildRules(item =>
        {
            item.RuleFor(i => i.ServiceId).NotEmpty();
            item.RuleFor(i => i.Quantity).GreaterThan(0).LessThanOrEqualTo(100);
        });
        RuleFor(x => x.CoinsToRedeem).GreaterThanOrEqualTo(0);
    }
}
