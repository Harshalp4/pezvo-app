namespace Pezvo.API.Application.Services;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Pure rules for per-order alarms and test orders.
///
/// Effective alarm of an order:
///   • AlarmMode Silent / Off → that, always;
///   • else a test order → the shop's test_order_alarm_mode (silent | off | ring, default silent);
///   • else ring (the ops app still applies quiet hours as before).
/// </summary>
public static class OrderAlarmPolicy
{
    public const string Ring = "ring";
    public const string Silent = "silent";
    public const string Off = "off";

    public const string TestModeKey = "test_order_alarm_mode";
    public const string TestPhonesKey = "test_phone_numbers";

    /// <summary>Settings that need alarms.settings (or settings.manage) to change.</summary>
    public static readonly IReadOnlySet<string> AlarmSettingKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "alarm_quiet_enabled", "alarm_quiet_start", "alarm_quiet_end", "alarm_quiet_allow_urgent",
        TestModeKey, TestPhonesKey,
    };

    /// <summary>test_order_alarm_mode value → silent | off | ring (anything else = silent).</summary>
    public static string NormalizeTestMode(string? value) =>
        (value ?? "").Trim().ToLowerInvariant() switch
        {
            Off => Off,
            Ring or "normal" => Ring,
            _ => Silent,
        };

    public static string Effective(OrderAlarmMode mode, bool isTest, string? testMode) => mode switch
    {
        OrderAlarmMode.Off => Off,
        OrderAlarmMode.Silent => Silent,
        _ => isTest ? NormalizeTestMode(testMode) : Ring,
    };

    /// <summary>"Normal" | "Silent" | "Off" → enum (case-insensitive); null when unknown.</summary>
    public static OrderAlarmMode? ParseMode(string? value) =>
        (value ?? "").Trim().ToLowerInvariant() switch
        {
            "normal" or "ring" => OrderAlarmMode.Normal,
            "silent" => OrderAlarmMode.Silent,
            "off" => OrderAlarmMode.Off,
            _ => null,
        };

    /// <summary>Last 10 digits of a phone number, or null when it has fewer.</summary>
    public static string? Last10(string? phone)
    {
        var digits = new string((phone ?? "").Where(char.IsDigit).ToArray());
        return digits.Length >= 10 ? digits[^10..] : null;
    }

    /// <summary>test_phone_numbers (comma / space / newline separated) → distinct last-10-digit numbers.</summary>
    public static IReadOnlyList<string> ParsePhones(string? setting) =>
        (setting ?? "")
            .Split(new[] { ',', ';', '\n', '\r' }, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(Last10)
            .Where(p => p != null)
            .Select(p => p!)
            .Distinct()
            .ToList();

    /// <summary>Normalised value to store for test_phone_numbers ("9876543210, 9123456780").</summary>
    public static string NormalizePhonesSetting(string? setting) => string.Join(", ", ParsePhones(setting));

    public static bool IsTestPhone(string? phone, string? setting)
    {
        var p = Last10(phone);
        return p != null && ParsePhones(setting).Contains(p);
    }

    /// <summary>A test order at creation: the customer is a test customer or their phone is listed.</summary>
    public static bool IsTestAtCreation(User? customer, string? testPhonesSetting) =>
        customer != null && (customer.IsTestCustomer || IsTestPhone(customer.Phone, testPhonesSetting));

    /// <summary>
    /// Paid online (payment gateway): such orders can't be marked test, the
    /// money is real and would vanish from the reports.
    /// </summary>
    public static bool IsPaidOnline(Order o) =>
        o.PaymentStatus is PaymentStatus.Captured or PaymentStatus.Authorized
        && (o.PaymentMethod == PaymentMethod.Razorpay || !string.IsNullOrEmpty(o.RazorpayPaymentId));

    /// <summary>Push data keys added to every job alarm for an order.</summary>
    public static void AddPushKeys(IDictionary<string, string> data, OrderAlarmInfo info)
    {
        data["isTest"] = info.IsTest ? "true" : "false";
        data["alarmMode"] = info.Effective;
    }

    public static string Label(OrderAlarmMode mode) => mode switch
    {
        OrderAlarmMode.Off => "Alarm off",
        OrderAlarmMode.Silent => "Silent",
        _ => "Normal",
    };
}

/// <summary>Alarm facts of one order, as the push and the job lists need them.</summary>
public record OrderAlarmInfo(OrderAlarmMode Mode, bool IsTest, string Effective)
{
    public static readonly OrderAlarmInfo Normal = new(OrderAlarmMode.Normal, false, OrderAlarmPolicy.Ring);
    public bool IsOff => Effective == OrderAlarmPolicy.Off;
    public bool IsSilent => Effective == OrderAlarmPolicy.Silent;
}

public interface IOrderAlarmResolver
{
    /// <summary>Effective alarm of an order (Normal for an unknown / empty id).</summary>
    Task<OrderAlarmInfo> ForOrderAsync(Guid orderId);
    Task<string> TestModeAsync();
    Task<string?> TestPhonesAsync();
}

public class OrderAlarmResolver : IOrderAlarmResolver
{
    private readonly AppDbContext _db;
    public OrderAlarmResolver(AppDbContext db) => _db = db;

    private Task<string?> ConfigAsync(string key) =>
        _db.AppConfigs.AsNoTracking().Where(c => c.Key == key && c.IsActive).Select(c => c.Value).FirstOrDefaultAsync();

    public async Task<string> TestModeAsync() => OrderAlarmPolicy.NormalizeTestMode(await ConfigAsync(OrderAlarmPolicy.TestModeKey));

    public Task<string?> TestPhonesAsync() => ConfigAsync(OrderAlarmPolicy.TestPhonesKey);

    public async Task<OrderAlarmInfo> ForOrderAsync(Guid orderId)
    {
        if (orderId == Guid.Empty) return OrderAlarmInfo.Normal;
        var o = await _db.Orders.AsNoTracking()
            .Where(x => x.Id == orderId)
            .Select(x => new { x.AlarmMode, x.IsTest })
            .FirstOrDefaultAsync();
        if (o == null) return OrderAlarmInfo.Normal;
        var testMode = o.IsTest && o.AlarmMode == OrderAlarmMode.Normal ? await TestModeAsync() : null;
        return new OrderAlarmInfo(o.AlarmMode, o.IsTest, OrderAlarmPolicy.Effective(o.AlarmMode, o.IsTest, testMode));
    }
}
