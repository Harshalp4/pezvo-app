namespace Pezvo.API.Application.Services;

using System.Globalization;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

/// <summary>
/// Builds the welcome popup's text from real data so the popup can never
/// promise something different from what the customer actually gets.
/// The reward line is never typed by an admin: it comes from the promo code
/// in the Coupons table (welcome_popup_coupon_code) when that code is live,
/// otherwise from the welcome wallet settings (welcome_wallet_amount,
/// welcome_wallet_expiry_days, wallet per-order caps). Used by both the app
/// endpoint and the admin preview, so preview == app.
/// </summary>
public static class WelcomePopupContent
{
    public const string DefaultTitle = "Welcome to Pezvo, {name}!";
    public const string DefaultMessage =
        "We pick up, clean and bring back your clothes. Here's a welcome gift for your first order.";

    public record Result(string Title, string Message, string RewardText, string CouponCode, string? CouponProblem);

    /// <param name="welcomeCredited">
    /// Amount of welcome money this user really received (null = use the
    /// current setting, i.e. what a new sign-up would get — admin preview).
    /// </param>
    public static async Task<Result> BuildAsync(
        AppDbContext db, WalletRules rules, string name,
        string title, string message, string couponCode, decimal? welcomeCredited)
    {
        var welcomeAmount = welcomeCredited ?? rules.WelcomeAmount;

        string reward = "";
        string code = "";
        string? problem = null;
        var wanted = (couponCode ?? "").Trim().ToUpperInvariant();
        if (wanted.Length > 0)
        {
            var promo = await db.PromoCodes.AsNoTracking().FirstOrDefaultAsync(p => p.Code == wanted);
            problem = CouponProblem(promo, DateTime.UtcNow);
            if (problem == null)
            {
                reward = DescribePromo(promo!);
                if (reward.Length > 0) code = promo!.Code;
                else problem = "This code's reward type can't be shown in the popup.";
            }
        }
        if (reward.Length == 0 && welcomeAmount > 0)
            reward = DescribeWelcomeWallet(welcomeAmount, rules);

        return new Result(
            Fill(string.IsNullOrWhiteSpace(title) ? DefaultTitle : title, name, welcomeAmount, rules.WelcomeExpiryDays),
            Fill(string.IsNullOrWhiteSpace(message) ? DefaultMessage : message, name, welcomeAmount, rules.WelcomeExpiryDays),
            reward, code, problem);
    }

    /// <summary>Null when the code can be redeemed now; otherwise why not (plain English).</summary>
    public static string? CouponProblem(PromoCode? p, DateTime nowUtc)
    {
        if (p == null) return "No coupon with this code.";
        if (!p.IsActive) return "This coupon is switched off.";
        if (p.StartsAt.HasValue && p.StartsAt.Value > nowUtc) return "This coupon hasn't started yet.";
        if (p.ExpiresAt <= nowUtc) return "This coupon has expired.";
        if (p.MaxTotalRedemptions.HasValue && p.TimesRedeemed >= p.MaxTotalRedemptions.Value)
            return "This coupon has been used up.";
        return null;
    }

    /// <summary>e.g. "20% off up to ₹200 on your first order (min order ₹199)".</summary>
    public static string DescribePromo(PromoCode p)
    {
        var scope = p.NewCustomersOnly ? "on your first order" : "on your order";
        var min = p.MinOrderAmount > 0 ? $" (min order {Rupees(p.MinOrderAmount)})" : "";
        return p.Type switch
        {
            RewardType.PercentDiscount when p.Value > 0 =>
                $"{Num(p.Value)}% off" + (p.MaxDiscountAmount is > 0 ? $" up to {Rupees(p.MaxDiscountAmount.Value)}" : "")
                + $" {scope}{min}",
            RewardType.FlatDiscount when p.Value > 0 => $"{Rupees(p.Value)} off {scope}{min}",
            RewardType.FreeDelivery => $"Free delivery {scope}{min}",
            _ => "",
        };
    }

    /// <summary>e.g. "₹300 added to your Pezvo wallet. Use up to ₹75 per order, within 90 days."</summary>
    public static string DescribeWelcomeWallet(decimal amount, WalletRules rules)
    {
        var line = $"{Rupees(amount)} added to your Pezvo wallet";
        var parts = new List<string>();
        // Mirrors WalletService.MaxWalletForOrderAsync: both caps apply together.
        var pct = rules.MaxPercentPerOrder > 0 && rules.MaxPercentPerOrder < 100;
        var rs = rules.MaxRupeesPerOrder > 0 && rules.MaxRupeesPerOrder < amount;
        if (pct && rs)
            parts.Add($"up to {Num(rules.MaxPercentPerOrder)}% of each order (max {Rupees(rules.MaxRupeesPerOrder)})");
        else if (pct)
            parts.Add($"up to {Num(rules.MaxPercentPerOrder)}% of each order");
        else if (rs)
            parts.Add($"up to {Rupees(rules.MaxRupeesPerOrder)} per order");
        if (rules.WelcomeExpiryDays > 0) parts.Add($"within {rules.WelcomeExpiryDays} days");
        return parts.Count == 0 ? line : $"{line}. Use {string.Join(", ", parts)}.";
    }

    /// <summary>Placeholders: {name}, {welcome_amount} (e.g. ₹300), {expiry_days} (e.g. 90).</summary>
    public static string Fill(string text, string name, decimal welcomeAmount, int expiryDays)
        => text.Replace("{name}", name)
            .Replace("{welcome_amount}", Rupees(welcomeAmount))
            .Replace("{expiry_days}", expiryDays.ToString(CultureInfo.InvariantCulture));

    private static string Num(decimal v) => v.ToString("0.##", CultureInfo.InvariantCulture);
    private static string Rupees(decimal v) => "₹" + Num(v);
}
