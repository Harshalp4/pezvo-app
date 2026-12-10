namespace Pezvo.API.Tests;

using Pezvo.API.Application.DTOs.Rewards;
using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

/// <summary>Welcome popup reward line comes from real data: pure, no database.</summary>
public class WelcomePopupContentTests
{
    private static readonly WalletRules Rules = new(300, 90, 20, 75);

    [Fact]
    public void Wallet_line_uses_amount_caps_and_expiry()
    {
        Assert.Equal("₹300 added to your Pezvo wallet. Use up to 20% of each order (max ₹75), within 90 days.",
            WelcomePopupContent.DescribeWelcomeWallet(300, Rules));
        Assert.Equal("₹300 added to your Pezvo wallet",
            WelcomePopupContent.DescribeWelcomeWallet(300, new WalletRules(300, 0, 0, 0)));
    }

    [Fact]
    public void Percent_promo_described_from_coupon()
    {
        var p = new PromoCode { Code = "HELLO20", Type = RewardType.PercentDiscount, Value = 20,
            MaxDiscountAmount = 200, MinOrderAmount = 199, NewCustomersOnly = true };
        Assert.Equal("20% off up to ₹200 on your first order (min order ₹199)", WelcomePopupContent.DescribePromo(p));
    }

    [Fact]
    public void Flat_promo_described_from_coupon()
    {
        var p = new PromoCode { Code = "FLAT50", Type = RewardType.FlatDiscount, Value = 50 };
        Assert.Equal("₹50 off on your order", WelcomePopupContent.DescribePromo(p));
    }

    [Fact]
    public void Coupon_problems()
    {
        var now = DateTime.UtcNow;
        Assert.NotNull(WelcomePopupContent.CouponProblem(null, now));
        Assert.NotNull(WelcomePopupContent.CouponProblem(new PromoCode { IsActive = false, ExpiresAt = now.AddDays(1) }, now));
        Assert.NotNull(WelcomePopupContent.CouponProblem(new PromoCode { IsActive = true, ExpiresAt = now.AddDays(-1) }, now));
        Assert.NotNull(WelcomePopupContent.CouponProblem(new PromoCode { IsActive = true, ExpiresAt = now.AddDays(1), MaxTotalRedemptions = 5, TimesRedeemed = 5 }, now));
        Assert.Null(WelcomePopupContent.CouponProblem(new PromoCode { IsActive = true, ExpiresAt = now.AddDays(1) }, now));
    }

    [Fact]
    public void Placeholders_filled()
    {
        Assert.Equal("Hi Riya, ₹300 is yours for 90 days",
            WelcomePopupContent.Fill("Hi {name}, {welcome_amount} is yours for {expiry_days} days", "Riya", 300, 90));
    }

    [Fact]
    public void Offer_ribbon_placeholders_filled_from_coupon()
    {
        var p = new PromoCode { Code = "HELLO20", Type = RewardType.PercentDiscount, Value = 20, MaxDiscountAmount = 150 };
        Assert.Equal("20% off, up to ₹150 · HELLO20",
            OfferRibbonPolicy.FillFromPromo("{discount} off, up to {cap} · {code}", p));
        Assert.Equal("Plain text", OfferRibbonPolicy.FillFromPromo("Plain text", p));
        Assert.True(OfferRibbonPolicy.HasPromoPlaceholders("SAVE {discount}"));
    }
}
