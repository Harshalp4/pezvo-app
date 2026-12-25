namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Endpoints;
using Pezvo.API.Application.DTOs.Marketing;
using Pezvo.API.Application.Services.Marketing;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using P = Pezvo.API.Application.Services.Marketing.AcquisitionAttributionPolicy;

public class AcquisitionAttributionPolicyTests
{
    private static readonly Guid A = Guid.NewGuid(), B = Guid.NewGuid(), C = Guid.NewGuid(), D = Guid.NewGuid();

    [Fact]
    public void Nothing_known_is_unknown() =>
        Assert.Equal(new P.Decision(null, P.Unknown), P.Decide(new P.Signals()));

    [Fact]
    public void Promo_code_beats_everything()
    {
        var d = P.Decide(new P.Signals(PromoChannelId: A, IsReferral: true, InstallChannelId: B, InstallMatch: "referrer",
            HeardFromChannelId: C, HeardFrom: "Pezvo salesperson"));
        Assert.Equal(new P.Decision(A, P.PromoCode), d);
    }

    [Fact]
    public void Referral_beats_install_link_and_answers()
    {
        var d = P.Decide(new P.Signals(IsReferral: true, InstallChannelId: B, InstallMatch: "referrer", HeardFrom: "YouTube"));
        Assert.Equal(new P.Decision(null, P.Referral), d);
    }

    [Fact]
    public void Install_link_beats_likely_and_self_reported()
    {
        Assert.Equal(new P.Decision(B, P.InstallLink),
            P.Decide(new P.Signals(InstallChannelId: B, InstallMatch: "referrer", HeardFromChannelId: C, HeardFrom: "x")));
        Assert.Equal(new P.Decision(B, P.LikelyClick),
            P.Decide(new P.Signals(InstallChannelId: B, InstallMatch: "likely", HeardFromChannelId: C, HeardFrom: "x")));
    }

    [Fact]
    public void Self_reported_with_and_without_channel()
    {
        Assert.Equal(new P.Decision(C, P.SelfReported), P.Decide(new P.Signals(HeardFromChannelId: C, HeardFrom: "Pezvo salesperson")));
        Assert.Equal(new P.Decision(null, P.SelfReported), P.Decide(new P.Signals(HeardFrom: "YouTube")));
    }

    [Fact]
    public void Stored_promo_attribution_is_never_overwritten()
    {
        // The code was later unlinked / a referral arrived: the promo channel stays.
        var d = P.Decide(new P.Signals(IsReferral: true, InstallChannelId: B, InstallMatch: "referrer",
            CurrentChannelId: D, CurrentMethod: P.PromoCode));
        Assert.Equal(new P.Decision(D, P.PromoCode), d);
        // Any other stored method is recomputed.
        Assert.Equal(new P.Decision(null, P.Referral),
            P.Decide(new P.Signals(IsReferral: true, CurrentChannelId: B, CurrentMethod: P.InstallLink)));
    }
}

public class MarketingLinksTests
{
    private const string AndroidUa = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36";
    private const string IosUa = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1";
    private const string DesktopUa = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36";

    [Fact]
    public void Detects_platforms_and_link_preview_bots()
    {
        Assert.Equal("android", MarketingLinks.Platform(AndroidUa));
        Assert.Equal("ios", MarketingLinks.Platform(IosUa));
        Assert.Equal("desktop", MarketingLinks.Platform(DesktopUa));
        Assert.True(MarketingLinks.IsBot("WhatsApp/2.23.20.0 A"));
        Assert.True(MarketingLinks.IsBot("facebookexternalhit/1.1"));
        Assert.True(MarketingLinks.IsBot(null));
        Assert.False(MarketingLinks.IsBot(IosUa));
    }

    [Fact]
    public void Builds_store_and_website_redirects()
    {
        var android = MarketingLinks.RedirectUrl("meta-diwali", "Society/Building", "android", null);
        Assert.Equal("https://play.google.com/store/apps/details?id=com.pezvo.customer&referrer="
            + Uri.EscapeDataString("utm_source=pezvo_go&utm_campaign=meta-diwali&utm_medium=society_building"), android);

        Assert.Equal("https://apps.apple.com/app/id6845356802?ct=meta-diwali&mt=8",
            MarketingLinks.RedirectUrl("meta-diwali", "Meta", "ios", null));
        Assert.Equal("https://apps.apple.com/app/id6845356802?pt=123456&ct=meta-diwali&mt=8",
            MarketingLinks.RedirectUrl("meta-diwali", "Meta", "ios", "123456"));
        Assert.Equal("https://apps.apple.com/app/id6845356802?ct=meta-diwali&mt=8",
            MarketingLinks.RedirectUrl("meta-diwali", "Meta", "ios", "not-a-token"));

        Assert.Equal("https://pezvo.in/?utm_source=instagram_influencer&utm_campaign=riya",
            MarketingLinks.RedirectUrl("riya", "Instagram influencer", "desktop", null));
        Assert.Equal("https://pezvo.in", MarketingLinks.RedirectUrl(null, null, "android", null));
    }

    [Fact]
    public void Slugs_are_strict()
    {
        Assert.True(MarketingLinks.IsValidSlug("meta-diwali-2"));
        Assert.False(MarketingLinks.IsValidSlug("Meta"));
        Assert.False(MarketingLinks.IsValidSlug("-x"));
        Assert.False(MarketingLinks.IsValidSlug("a b"));
        Assert.False(MarketingLinks.IsValidSlug(""));
        Assert.False(MarketingLinks.IsValidSlug("poster-20261220"));
        Assert.Equal("diwali-meta-ad-2", MarketingLinks.Slugify("Diwali Meta ad #2"));
    }

    [Fact]
    public void Ip_hash_rotates_daily_and_never_contains_the_ip()
    {
        var d1 = new DateTime(2026, 12, 1, 10, 0, 0, DateTimeKind.Utc);
        var h1 = MarketingLinks.HashIp("49.36.1.2", d1, "s");
        Assert.Equal(64, h1.Length);
        Assert.DoesNotContain("49.36", h1);
        Assert.Equal(h1, MarketingLinks.HashIp("49.36.1.2", d1.AddHours(5), "s"));
        Assert.NotEqual(h1, MarketingLinks.HashIp("49.36.1.2", d1.AddDays(1), "s"));
        Assert.Equal(3, MarketingLinks.HashesForWindow("1.1.1.1", d1, TimeSpan.FromHours(48), "s").Count);
    }

    [Fact]
    public void Parses_install_referrer()
    {
        var (s, c, m) = MarketingLinks.ParseReferrer("utm_source=pezvo_go&utm_campaign=meta-diwali&utm_medium=meta");
        Assert.Equal(("pezvo_go", "meta-diwali", "meta"), (s, c, m));
        Assert.Equal((null, null, null), MarketingLinks.ParseReferrer("utm_source=a%40b.com"));
        Assert.Equal(("google-play", null, "organic"), MarketingLinks.ParseReferrer("utm_source=google-play&utm_medium=organic"));
    }

    [Fact]
    public void Spend_is_prorated_by_day()
    {
        var dec = new DateOnly(2026, 12, 1);
        Assert.Equal(3100m, MarketingService.ProratedSpend(dec, 3100m, new DateOnly(2026, 11, 1), new DateOnly(2027, 1, 31)));
        Assert.Equal(1000m, MarketingService.ProratedSpend(dec, 3100m, new DateOnly(2026, 12, 1), new DateOnly(2026, 12, 10)));
        Assert.Equal(0m, MarketingService.ProratedSpend(dec, 3100m, new DateOnly(2027, 1, 1), new DateOnly(2027, 1, 10)));
    }

    [Fact]
    public void Csv_escapes_and_neutralises_formulas()
    {
        var row = new SourceRowDto("k", "=HYPERLINK(\"x\")", null, "Meta", true, 1, 0, 2, 1, 0, 100m, 10m, 50m, 50m, 100m, 0);
        var csv = MarketingEndpoints.ToCsv(new() { row }, row with { Label = "Total" });
        Assert.Contains("\"'=HYPERLINK(\"\"x\"\")\"", csv);
        Assert.StartsWith("Source,Type,", csv);
    }
}

[Collection("pg")]
public class MarketingServiceTests
{
    private const string AndroidUa = "Mozilla/5.0 (Linux; Android 14) Mobile";
    private const string IosUa = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_2 like Mac OS X) Mobile/15E148";
    private readonly PostgresFixture _pg;
    public MarketingServiceTests(PostgresFixture pg) => _pg = pg;

    private MarketingService Svc() => new(_pg.NewContext(), "test-secret");

    private async Task<MarketingChannel> ChannelAsync(string type = "Meta", bool active = true, string? salesperson = null)
    {
        await using var db = _pg.NewContext();
        var c = new MarketingChannel
        {
            Id = Guid.NewGuid(), Slug = "t-" + new string(Guid.NewGuid().ToString("N").Select(ch => char.IsDigit(ch) ? (char)('g' + ch - '0') : ch).Take(12).ToArray()), Name = type + " test " + Guid.NewGuid().ToString("N")[..4],
            Type = type, IsActive = active, SalespersonName = salesperson,
        };
        db.MarketingChannels.Add(c);
        await db.SaveChangesAsync();
        return c;
    }

    private async Task<User> UserAsync(DateTime? createdAt = null, Action<User>? tweak = null)
    {
        await using var db = _pg.NewContext();
        var tag = Guid.NewGuid().ToString("N");
        var u = new User
        {
            Id = Guid.NewGuid(), FirebaseUid = "mk-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Marketing Test", ReferralCode = tag[..8].ToUpperInvariant(), CreatedAt = createdAt ?? DateTime.UtcNow,
        };
        tweak?.Invoke(u);
        db.Users.Add(u);
        await db.SaveChangesAsync();
        return u;
    }

    private async Task<Order> OrderAsync(Guid userId, decimal total, OrderStatus status = OrderStatus.Delivered,
        DateTime? at = null, decimal couponDiscount = 0, string? campaign = null)
    {
        await using var db = _pg.NewContext();
        var addr = new Address { Id = Guid.NewGuid(), UserId = userId, Label = "Home", AddressLine1 = "1 Test Rd", City = "Kalyan", Pincode = "421204" };
        var o = new Order
        {
            Id = Guid.NewGuid(), OrderNumber = "PZM-" + Guid.NewGuid().ToString("N")[..12].ToUpperInvariant(), UserId = userId,
            AddressId = addr.Id, Status = status, TotalAmount = total, SubTotal = total + couponDiscount,
            CouponDiscount = couponDiscount, CreatedAt = at ?? DateTime.UtcNow, CampaignUtm = campaign,
        };
        db.Addresses.Add(addr);
        db.Orders.Add(o);
        await db.SaveChangesAsync();
        return o;
    }

    // ── /go/{slug} ──────────────────────────────────────────────────────────

    [Fact]
    public async Task Go_redirects_per_platform_and_records_a_hashed_click()
    {
        var ch = await ChannelAsync("Poster");
        var now = DateTime.UtcNow;

        var android = await Svc().ResolveGoAsync(ch.Slug, AndroidUa, "49.36.10.20", now);
        Assert.StartsWith("https://play.google.com/store/apps/details?id=com.pezvo.customer&referrer=", android);
        Assert.Contains(Uri.EscapeDataString($"utm_campaign={ch.Slug}"), android);

        var ios = await Svc().ResolveGoAsync(ch.Slug.ToUpperInvariant(), IosUa, "49.36.10.21", now);
        Assert.Equal($"https://apps.apple.com/app/id6845356802?ct={ch.Slug}&mt=8", ios);

        var web = await Svc().ResolveGoAsync(ch.Slug, "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0)", "49.36.10.22", now);
        Assert.Equal($"https://pezvo.in/?utm_source=poster&utm_campaign={ch.Slug}", web);

        // Same person again within 30s is not a second click; a WhatsApp preview is no click at all.
        await Svc().ResolveGoAsync(ch.Slug, AndroidUa, "49.36.10.20", now.AddSeconds(5));
        await Svc().ResolveGoAsync(ch.Slug, "WhatsApp/2.23", "49.36.10.30", now);

        await using var db = _pg.NewContext();
        var clicks = await db.MarketingClicks.Where(c => c.ChannelId == ch.Id).OrderBy(c => c.Platform).ToListAsync();
        Assert.Equal(new[] { "android", "desktop", "ios" }, clicks.Select(c => c.Platform));
        Assert.All(clicks, c => { Assert.Equal(64, c.IpHash.Length); Assert.DoesNotContain("49.36", c.IpHash); });
        Assert.Equal(MarketingLinks.HashIp("49.36.10.20", now, "test-secret"), clicks.Single(c => c.Platform == "android").IpHash);
    }

    [Fact]
    public async Task Go_uses_the_apple_provider_token_setting()
    {
        var ch = await ChannelAsync("YouTube");
        await _pg.SetConfigAsync(MarketingService.AppleProviderTokenKey, "118000");
        try
        {
            var ios = await Svc().ResolveGoAsync(ch.Slug, IosUa, "10.0.0.9", DateTime.UtcNow);
            Assert.Equal($"https://apps.apple.com/app/id6845356802?pt=118000&ct={ch.Slug}&mt=8", ios);
        }
        finally { await _pg.SetConfigAsync(MarketingService.AppleProviderTokenKey, ""); }
    }

    [Fact]
    public async Task Unknown_or_inactive_slug_goes_to_the_website_without_a_click()
    {
        var off = await ChannelAsync("Leaflet", active: false);
        Assert.Equal("https://pezvo.in", await Svc().ResolveGoAsync("no-such-link-xyz", AndroidUa, "1.2.3.4", DateTime.UtcNow));
        Assert.Equal("https://pezvo.in", await Svc().ResolveGoAsync("../etc", AndroidUa, "1.2.3.4", DateTime.UtcNow));
        Assert.Equal("https://pezvo.in", await Svc().ResolveGoAsync(off.Slug, AndroidUa, "1.2.3.4", DateTime.UtcNow));
        await using var db = _pg.NewContext();
        Assert.False(await db.MarketingClicks.AnyAsync(c => c.ChannelId == off.Id));
    }

    // ── Install attribution ─────────────────────────────────────────────────

    [Fact]
    public async Task Android_referrer_attributes_the_channel_once()
    {
        var ch = await ChannelAsync("Meta");
        var u = await UserAsync();
        var referrer = $"utm_source=pezvo_go&utm_campaign={ch.Slug}&utm_medium=meta";
        var r = await Svc().RecordInstallAsync(u.Id, new InstallAttributionRequest(referrer, null, null, null, "android"), "5.5.5.5", DateTime.UtcNow);

        Assert.Equal("referrer", r!.InstallMatch);
        Assert.Equal(ch.Slug, r.ChannelSlug);
        Assert.Equal(P.InstallLink, r.Method);
        await using var db = _pg.NewContext();
        var saved = await db.Users.SingleAsync(x => x.Id == u.Id);
        Assert.Equal(ch.Id, saved.InstallChannelId);
        Assert.Equal(ch.Id, saved.AttributedChannelId);
        Assert.Equal(P.InstallLink, saved.AttributionMethod);
        Assert.Equal(referrer, saved.InstallReferrerRaw);
        Assert.Equal(("pezvo_go", ch.Slug, "meta"), (saved.InstallUtmSource, saved.InstallUtmCampaign, saved.InstallUtmMedium));

        // A second report never changes the first one.
        var other = await ChannelAsync("YouTube");
        await Svc().RecordInstallAsync(u.Id, new InstallAttributionRequest($"utm_source=pezvo_go&utm_campaign={other.Slug}", null, null, null, "android"), null, DateTime.UtcNow);
        await using var db2 = _pg.NewContext();
        Assert.Equal(ch.Id, (await db2.Users.SingleAsync(x => x.Id == u.Id)).InstallChannelId);
    }

    [Fact]
    public async Task Ios_matches_a_recent_iphone_click_on_the_same_network_only()
    {
        var ch = await ChannelAsync("Instagram influencer");
        var now = DateTime.UtcNow;
        await Svc().ResolveGoAsync(ch.Slug, IosUa, "100.64.7.7", now.AddHours(-30));

        var match = await UserAsync();
        var r = await Svc().RecordInstallAsync(match.Id, new InstallAttributionRequest(null, null, null, null, "ios"), "100.64.7.7", now);
        Assert.Equal("likely", r!.InstallMatch);
        Assert.Equal(P.LikelyClick, r.Method);

        var otherNetwork = await UserAsync();
        var r2 = await Svc().RecordInstallAsync(otherNetwork.Id, new InstallAttributionRequest(null, null, null, null, "ios"), "100.64.7.8", now);
        Assert.Null(r2!.InstallMatch);
        Assert.Equal(P.Unknown, r2.Method);
    }

    [Fact]
    public async Task Ios_click_older_than_48h_does_not_match()
    {
        var ch = await ChannelAsync("Meta");
        var now = DateTime.UtcNow;
        await Svc().ResolveGoAsync(ch.Slug, IosUa, "100.64.9.9", now.AddHours(-49));
        // An Android click from the same network is never an iPhone match either.
        await Svc().ResolveGoAsync(ch.Slug, AndroidUa, "100.64.9.9", now.AddHours(-1));
        var u = await UserAsync();
        var r = await Svc().RecordInstallAsync(u.Id, new InstallAttributionRequest(null, null, null, null, "ios"), "100.64.9.9", now);
        Assert.Null(r!.InstallMatch);
    }

    [Fact]
    public async Task Promo_code_attribution_is_not_overwritten_by_install_link()
    {
        var promoChannel = await ChannelAsync("Salesperson", salesperson: "Test Seller");
        var linkChannel = await ChannelAsync("Meta");
        var u = await UserAsync(tweak: x => { x.AttributedChannelId = promoChannel.Id; x.AttributionMethod = P.PromoCode; });
        var r = await Svc().RecordInstallAsync(u.Id,
            new InstallAttributionRequest($"utm_source=pezvo_go&utm_campaign={linkChannel.Slug}", null, null, null, "android"), null, DateTime.UtcNow);
        Assert.Equal(P.PromoCode, r!.Method);
        await using var db = _pg.NewContext();
        var saved = await db.Users.SingleAsync(x => x.Id == u.Id);
        Assert.Equal(promoChannel.Id, saved.AttributedChannelId);
        Assert.Equal(linkChannel.Id, saved.InstallChannelId); // still recorded, just lower priority
    }

    [Fact]
    public async Task Heard_from_salesperson_is_saved_once_and_attributes()
    {
        var seller = await ChannelAsync("Salesperson", salesperson: "Test Seller");
        var u = await UserAsync();
        var opts = await Svc().GetHeardFromAsync(u.Id);
        Assert.False(opts!.AlreadyAsked);
        Assert.Contains(MarketingLinks.SalespersonAnswer, opts.Options);
        Assert.Contains(opts.Salespeople, s => s.Id == seller.Id && s.Name == "Test Seller");

        Assert.Null(await Svc().SaveHeardFromAsync(u.Id, new HeardFromRequest("pezvo SALESPERSON", null, seller.Id), DateTime.UtcNow));
        Assert.Null(await Svc().SaveHeardFromAsync(u.Id, new HeardFromRequest("YouTube"), DateTime.UtcNow)); // ignored
        await using var db = _pg.NewContext();
        var saved = await db.Users.SingleAsync(x => x.Id == u.Id);
        Assert.Equal(MarketingLinks.SalespersonAnswer, saved.HeardFrom);
        Assert.Equal(seller.Id, saved.HeardFromChannelId);
        Assert.Equal(seller.Id, saved.AttributedChannelId);
        Assert.Equal(P.SelfReported, saved.AttributionMethod);
        Assert.True((await Svc().GetHeardFromAsync(u.Id))!.AlreadyAsked);

        var skipper = await UserAsync();
        await Svc().SaveHeardFromAsync(skipper.Id, new HeardFromRequest(null, Skipped: true), DateTime.UtcNow);
        Assert.True((await Svc().GetHeardFromAsync(skipper.Id))!.AlreadyAsked);
        Assert.Equal("Unknown salesperson", await Svc().SaveHeardFromAsync((await UserAsync()).Id,
            new HeardFromRequest(MarketingLinks.SalespersonAnswer, null, Guid.NewGuid()), DateTime.UtcNow));
    }

    // ── Sources report ──────────────────────────────────────────────────────

    [Fact]
    public async Task Sources_report_numbers_on_a_small_dataset()
    {
        // Range: January 2031 (no other test creates users then).
        var from = new DateOnly(2031, 1, 1);
        var to = new DateOnly(2031, 1, 31);
        var inRange = new DateTime(2031, 1, 10, 6, 0, 0, DateTimeKind.Utc);
        var now = new DateTime(2031, 3, 1, 0, 0, 0, DateTimeKind.Utc);

        var meta = await ChannelAsync("Meta");
        var seller = await ChannelAsync("Salesperson", salesperson: "Test Seller");
        await using (var db = _pg.NewContext())
        {
            db.MarketingSpends.Add(new MarketingSpend { Id = Guid.NewGuid(), ChannelId = meta.Id, Month = new DateOnly(2031, 1, 1), Amount = 3100m });
            db.MarketingSpends.Add(new MarketingSpend { Id = Guid.NewGuid(), ChannelId = meta.Id, Month = new DateOnly(2031, 2, 1), Amount = 9999m }); // outside
            db.PromoCodes.Add(new PromoCode { Id = Guid.NewGuid(), Code = "MK" + Guid.NewGuid().ToString("N")[..8].ToUpperInvariant(),
                Title = "Seller code", Value = 10, ExpiresAt = now.AddYears(1), MarketingChannelId = seller.Id });
            await db.SaveChangesAsync();
        }
        string sellerCode;
        await using (var db = _pg.NewContext())
            sellerCode = await db.PromoCodes.Where(p => p.MarketingChannelId == seller.Id).Select(p => p.Code).SingleAsync();

        // Meta: 3 signups via install link (one via an old-app order campaign), 2 ordered, 1 repeat.
        var m1 = await UserAsync(inRange, u => { u.InstallChannelId = meta.Id; u.InstallMatch = "referrer"; });
        var m2 = await UserAsync(inRange.AddDays(8), u => { u.InstallChannelId = meta.Id; u.InstallMatch = "referrer"; });
        var m3 = await UserAsync(inRange.AddDays(1));
        await OrderAsync(m1.Id, 400m, at: inRange.AddDays(1), couponDiscount: 50m);
        await OrderAsync(m1.Id, 600m, at: now.AddDays(-5));                             // after range: still counts
        await OrderAsync(m1.Id, 999m, OrderStatus.Cancelled, at: inRange.AddDays(2));  // cancelled: ignored
        await OrderAsync(m3.Id, 300m, OrderStatus.InProcess, at: inRange.AddDays(2),
            campaign: $"utm_source=pezvo_go&utm_medium=meta&utm_campaign={meta.Slug}"); // counts as first order, no revenue yet
        // Seller: promo code first-touch (beats the Meta install referrer).
        var s1 = await UserAsync(inRange, u => { u.AcquisitionSourceCode = sellerCode; u.InstallChannelId = meta.Id; u.InstallMatch = "referrer"; });
        await OrderAsync(s1.Id, 200m, at: inRange.AddDays(3));
        // Self-reported without a channel, and unknown.
        var y1 = await UserAsync(inRange, u => u.HeardFrom = "YouTube");
        await UserAsync(inRange);
        // Outside the range: not in the cohort.
        await UserAsync(new DateTime(2031, 2, 2, 0, 0, 0, DateTimeKind.Utc), u => { u.InstallChannelId = meta.Id; u.InstallMatch = "referrer"; });

        // Clicks (2 in range, 1 outside) and an Android install that came via the link.
        await using (var db = _pg.NewContext())
        {
            db.MarketingClicks.AddRange(
                new MarketingClick { Id = Guid.NewGuid(), ChannelId = meta.Id, At = inRange, Platform = "android", IpHash = "a" },
                new MarketingClick { Id = Guid.NewGuid(), ChannelId = meta.Id, At = inRange.AddDays(3), Platform = "ios", IpHash = "b" },
                new MarketingClick { Id = Guid.NewGuid(), ChannelId = meta.Id, At = new DateTime(2031, 2, 5, 0, 0, 0, DateTimeKind.Utc), Platform = "ios", IpHash = "c" });
            db.AppInstallations.Add(new AppInstallation { Id = Guid.NewGuid(), FirstObservedAt = inRange,
                CampaignUtm = $"utm_source=pezvo_go&utm_medium=meta&utm_campaign={meta.Slug}" });
            await db.SaveChangesAsync();
        }

        var r = await Svc().GetSourcesReportAsync(from, to, now);

        var metaRow = r.Rows.Single(x => x.ChannelId == meta.Id);
        Assert.Equal(2, metaRow.Clicks);
        Assert.Equal(1, metaRow.AndroidInstalls);
        Assert.Equal(3, metaRow.Signups);
        Assert.Equal(2, metaRow.FirstOrders);      // m1 + m3
        Assert.Equal(1, metaRow.RepeatCustomers);  // m1
        Assert.Equal(1000m, metaRow.Revenue);      // m1 delivered 400 + 600; m3 not delivered/paid yet
        Assert.Equal(50m, metaRow.Discount);
        Assert.Equal(3100m, metaRow.Spend);
        Assert.Equal(1550m, metaRow.CostPerCustomer);
        Assert.Equal(500m, metaRow.RevenuePerCustomer);
        Assert.Equal(50.0, metaRow.RepeatRate);

        var sellerRow = r.Rows.Single(x => x.ChannelId == seller.Id);
        Assert.Equal((1, 1, 200m), (sellerRow.Signups, sellerRow.FirstOrders, sellerRow.Revenue));
        Assert.Null(sellerRow.CostPerCustomer);

        Assert.Equal(1, r.Rows.Single(x => x.Key == "self:YouTube").Signups);
        Assert.Equal(1, r.Rows.Single(x => x.Key == "unknown").Signups);
        Assert.Equal(6, r.Totals.Signups);
        Assert.Equal(1200m, r.Totals.Revenue);

        Assert.Equal(3, r.ByType.Single(x => x.Type == "Meta" && x.Signups > 0).Signups);
        var lead = r.Salespeople.Single(s => s.ChannelId == seller.Id);
        Assert.Equal(("Test Seller", 1, 200m), (lead.SalespersonName, lead.FirstOrders, lead.Revenue));
        Assert.Contains(r.HeardFrom, h => h.Answer == "YouTube" && h.Count == 1 && h.AlsoTracked == 0);
        Assert.Equal(1, r.Methods.Single(m => m.Method == P.PromoCode).Count);
        Assert.Equal(3, r.Methods.Single(m => m.Method == P.InstallLink).Count);

        // Weekly chart: weeks cover the range, counts add up to the cohort.
        Assert.Equal("2030-12-30", r.Weekly.Weeks.First()); // Monday on/before 1 Jan 2031
        Assert.Equal(6, r.Weekly.Series.Sum(s => s.Counts.Sum()));
        Assert.Equal(3, r.Weekly.Series.Single(s => s.Type == "Meta").Counts.Sum());
    }

    [Fact]
    public async Task Sources_report_with_no_data_is_empty_but_valid()
    {
        var r = await Svc().GetSourcesReportAsync(new DateOnly(2035, 5, 7), new DateOnly(2035, 5, 13), new DateTime(2035, 6, 1, 0, 0, 0, DateTimeKind.Utc));
        Assert.Equal(0, r.Totals.Signups);
        Assert.Null(r.Totals.CostPerCustomer);
        Assert.All(r.Rows, x => Assert.Equal(0, x.Signups));
        Assert.Single(r.Weekly.Weeks);
        Assert.Empty(r.Weekly.Series);
    }

    [Fact]
    public async Task Customer_attribution_shows_channel_method_and_answer()
    {
        var ch = await ChannelAsync("Poster");
        var u = await UserAsync(tweak: x => { x.InstallChannelId = ch.Id; x.InstallMatch = "referrer"; x.InstallUtmCampaign = ch.Slug; x.HeardFrom = "Poster or leaflet"; });
        var a = await Svc().GetCustomerAttributionAsync(u.Id);
        Assert.Equal(ch.Name, a!.ChannelName);
        Assert.Equal(P.InstallLink, a.Method);
        Assert.Equal("install link", a.MethodLabel);
        Assert.Equal("Poster or leaflet", a.HeardFrom);
        Assert.Equal(ch.Slug, a.InstallCampaign);
    }

    // ── Sources report: Refer & Earn ────────────────────────────────────────

    private async Task ReferralAsync(User referrer, User friend, DateTime at, ReferralStatus status = ReferralStatus.Pending, int coins = 0)
    {
        await using var db = _pg.NewContext();
        db.Referrals.Add(new Referral
        {
            Id = Guid.NewGuid(), ReferrerUserId = referrer.Id, ReferredUserId = friend.Id, ReferralCode = referrer.ReferralCode,
            Status = status, CoinsEarned = coins, CreatedAt = at,
        });
        await db.SaveChangesAsync();
    }

    [Fact]
    public async Task Referral_insights_count_friends_orders_coins_and_top_referrers()
    {
        var from = new DateOnly(2033, 3, 1);
        var to = new DateOnly(2033, 3, 31);
        var inRange = new DateTime(2033, 3, 10, 6, 0, 0, DateTimeKind.Utc);
        var now = new DateTime(2033, 6, 1, 0, 0, 0, DateTimeKind.Utc);

        var a = await UserAsync(inRange.AddDays(-60), u => u.Name = "Asha Referrer");
        var b = await UserAsync(inRange.AddDays(-60), u => u.Name = "Bina Referrer");

        // A: three friends.
        var f1 = await UserAsync(inRange);
        await ReferralAsync(a, f1, inRange, ReferralStatus.Completed, 500);
        await OrderAsync(f1.Id, 400m, at: inRange.AddDays(1));
        await OrderAsync(f1.Id, 600m, at: inRange.AddDays(20));
        await OrderAsync(f1.Id, 999m, OrderStatus.Cancelled, at: inRange.AddDays(2)); // cancelled: ignored
        var testOrder = await OrderAsync(f1.Id, 5000m, at: inRange.AddDays(3));       // test order: ignored
        await using (var db = _pg.NewContext())
            await db.Orders.Where(o => o.Id == testOrder.Id).ExecuteUpdateAsync(x => x.SetProperty(o => o.IsTest, true));

        var f2 = await UserAsync(inRange);
        await ReferralAsync(a, f2, inRange, ReferralStatus.AwaitingCheck);
        await OrderAsync(f2.Id, 250m, OrderStatus.InProcess, at: inRange.AddDays(1)); // first order, no revenue yet

        // 1 Mar 00:30 IST = 28 Feb 19:00 UTC: inside the IST range.
        var f3 = await UserAsync(inRange);
        await ReferralAsync(a, f3, new DateTime(2033, 2, 28, 19, 0, 0, DateTimeKind.Utc), ReferralStatus.Rejected);

        // B: one paid (not yet delivered) friend, one with only a test order.
        var g1 = await UserAsync(inRange);
        await ReferralAsync(b, g1, inRange);
        var paid = await OrderAsync(g1.Id, 300m, OrderStatus.InProcess, at: inRange.AddDays(1));
        var g2 = await UserAsync(inRange);
        await ReferralAsync(b, g2, inRange);
        var g2Test = await OrderAsync(g2.Id, 700m, at: inRange.AddDays(1));
        await using (var db = _pg.NewContext())
        {
            await db.Orders.Where(o => o.Id == paid.Id).ExecuteUpdateAsync(x => x.SetProperty(o => o.PaymentStatus, PaymentStatus.Captured));
            await db.Orders.Where(o => o.Id == g2Test.Id).ExecuteUpdateAsync(x => x.SetProperty(o => o.IsTest, true));
        }

        // Left out: test friend, test referrer, outside the range (1 Apr 01:30 IST).
        var testFriend = await UserAsync(inRange, u => u.IsTestCustomer = true);
        await ReferralAsync(a, testFriend, inRange, ReferralStatus.Completed, 500);
        await OrderAsync(testFriend.Id, 800m, at: inRange.AddDays(1));
        var testReferrer = await UserAsync(inRange.AddDays(-60), u => u.IsTestCustomer = true);
        var t1 = await UserAsync(inRange);
        await ReferralAsync(testReferrer, t1, inRange);
        var late = await UserAsync(inRange);
        await ReferralAsync(a, late, new DateTime(2033, 3, 31, 20, 0, 0, DateTimeKind.Utc));
        await OrderAsync(late.Id, 900m, at: inRange.AddDays(25));

        var r = await Svc().GetReferralInsightsAsync(from, to, now);

        Assert.Equal(5, r.Signups);           // f1 f2 f3 g1 g2
        Assert.Equal(3, r.FirstOrders);       // f1 f2 g1
        Assert.Equal(1, r.RepeatCustomers);   // f1
        Assert.Equal(1300m, r.Revenue);       // f1 400 + 600, g1 paid 300
        Assert.Equal((500, 500), (r.CoinsToReferrers, r.CoinsToFriends));
        Assert.Equal((1, 1, 1), (r.Rewarded, r.AwaitingCheck, r.Rejected));

        Assert.Equal(2, r.TopReferrers.Count);
        var top = r.TopReferrers[0];
        Assert.Equal((a.Id, "Asha Referrer", a.ReferralCode), (top.CustomerId, top.Name, top.ReferralCode));
        Assert.Equal((3, 2, 1000m, 500), (top.Signups, top.FirstOrders, top.Revenue, top.CoinsEarned));
        Assert.NotEqual(a.Phone, top.Phone);  // masked by default
        var second = r.TopReferrers[1];
        Assert.Equal((b.Id, 2, 1, 300m, 0), (second.CustomerId, second.Signups, second.FirstOrders, second.Revenue, second.CoinsEarned));

        var full = await Svc().GetReferralInsightsAsync(from, to, now, showFullPhone: true);
        Assert.Equal(a.Phone, full.TopReferrers[0].Phone);

        // The Sources report carries the same block.
        var report = await Svc().GetSourcesReportAsync(from, to, now);
        Assert.Equal(5, report.Referrals.Signups);
        Assert.Equal(1300m, report.Referrals.Revenue);
    }

    [Fact]
    public async Task Referral_insights_with_no_referrals_are_empty()
    {
        var r = await Svc().GetReferralInsightsAsync(new DateOnly(2035, 5, 7), new DateOnly(2035, 5, 13), new DateTime(2035, 6, 1, 0, 0, 0, DateTimeKind.Utc));
        Assert.Equal(0, r.Signups);
        Assert.Equal(0m, r.Revenue);
        Assert.Empty(r.TopReferrers);
    }
}
