namespace Pezvo.API.Application.Services;

using Pezvo.API.Domain.Entities;

public static class LeadAttributionPolicy
{
    public static bool CanAttribute(Lead lead, string customerPhone)
    {
        static string Normalize(string value)
        {
            var digits = new string(value.Where(char.IsDigit).ToArray());
            return digits.Length == 10 ? "91" + digits : digits;
        }
        var phone = Normalize(customerPhone);
        var source = lead.Source?.Trim();
        return phone.Length == 12 && phone.StartsWith("91")
            && Normalize(lead.Phone) == phone
            && !string.Equals(source, "app-open", StringComparison.OrdinalIgnoreCase)
            && !string.Equals(source, "internal_setup_test", StringComparison.OrdinalIgnoreCase)
            && (lead.Utm?.Length ?? 0) <= 2000 && (lead.Source?.Length ?? 0) <= 200;
    }
}
