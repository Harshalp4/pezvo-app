namespace Pezvo.API.Domain.Enums;

/// How the customer paid for an order. Used by the rider's manual
/// "collect payment" step while Razorpay isn't live yet. Null means no
/// payment has been recorded.
public enum PaymentMethod
{
    Cash = 0,
    Upi = 1,
    Razorpay = 2
}
