namespace Pezvo.API.Tests;

using System.Reflection;
using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Mappings;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.CareLevels;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;
using Pezvo.API.Infrastructure.Repositories;

/// <summary>Pure care level maths: prices, rounding, coins, express, turnaround.</summary>
public class CareLevelPricingTests
{
    [Theory]
    [InlineData(19, 0.80, 15)]   // shirt Regular
    [InlineData(19, 1.15, 22)]   // shirt Premium (21.85)
    [InlineData(19, 1.70, 32)]   // shirt Premium Express (32.30)
    [InlineData(59, 0.80, 47)]   // saree 47.2
    [InlineData(59, 1.15, 68)]   // 67.85
    [InlineData(59, 1.70, 100)]  // 100.3
    [InlineData(25, 0.90, 23)]   // 22.5 → halves round up
    [InlineData(229, 1.70, 389)] // 389.3
    public void Level_price_is_base_times_multiplier_rounded_to_rupees(decimal basePrice, decimal mult, decimal expected) =>
        Assert.Equal(expected, CareLevelPricing.LevelPrice(basePrice, mult));

    [Fact]
    public void Admin_override_wins_over_computed_price()
    {
        Assert.Equal(25m, CareLevelPricing.LevelPrice(19, 1.15m, 25m));
        Assert.Equal(0m, CareLevelPricing.LevelPrice(19, 1.15m, 0m)); // free is a valid override
    }

    [Fact]
    public void Coins_multiplier_one_gives_exactly_the_old_formula()
    {
        foreach (var total in new[] { 0m, 49m, 149.5m, 999.99m, 2500m })
            Assert.Equal((int)(total * (1m / 100m) * 10), CareLevelPricing.CoinsEarned(total, 1m, 10));
    }

    [Fact]
    public void Premium_orders_earn_double_coins()
    {
        Assert.Equal(20, CareLevelPricing.CoinsEarned(200m, 1m, 10, 1m));
        Assert.Equal(40, CareLevelPricing.CoinsEarned(200m, 1m, 10, 2m));
    }

    [Fact]
    public void Order_coin_multiplier_weights_lines_by_money()
    {
        // No lines yet (rider counts): the order's level decides.
        Assert.Equal(2m, CareLevelPricing.OrderCoinMultiplier(Array.Empty<(decimal, decimal)>(), 2m));
        // No lines, no level: normal coins.
        Assert.Equal(1m, CareLevelPricing.OrderCoinMultiplier(Array.Empty<(decimal, decimal)>(), null));
        // ₹100 Premium (2×) + ₹100 plain (1×) = 1.5×.
        Assert.Equal(1.5m, CareLevelPricing.OrderCoinMultiplier(new[] { (100m, 2m), (100m, 1m) }, 2m));
        // Legacy lines (multiplier 1) stay 1× whatever the order says.
        Assert.Equal(1m, CareLevelPricing.OrderCoinMultiplier(new[] { (50m, 1m) }, null));
    }

    [Fact]
    public void Express_surcharge_skips_care_level_lines()
    {
        Assert.Equal(300m, CareLevelPricing.ExpressChargeBase(300m, 0m));   // legacy: whole subtotal
        Assert.Equal(200m, CareLevelPricing.ExpressChargeBase(300m, 100m));
        Assert.Equal(0m, CareLevelPricing.ExpressChargeBase(96m, 96m));     // all lines levelled
        Assert.Equal(53m, CareLevelPricing.ExpressChargeBase(149m, 96m));   // min-order top-up only
    }

    [Fact]
    public void Turnaround_comes_from_the_level_else_settings()
    {
        Assert.Equal(24, CareLevelPricing.TurnaroundHours(24, false, 48, 24));
        Assert.Equal(48, CareLevelPricing.TurnaroundHours(48, true, 48, 24));
        Assert.Equal(48, CareLevelPricing.TurnaroundHours(null, false, 48, 24));
        Assert.Equal(24, CareLevelPricing.TurnaroundHours(null, true, 48, 24));
    }

    [Theory]
    [InlineData("premium", "premium")]
    [InlineData(" Premium ", "premium")]
    [InlineData("EXPRESS", "express")]
    [InlineData("premium_express", "express")]
    [InlineData("regular", "regular")]
    [InlineData("gold", null)]
    [InlineData("", null)]
    [InlineData(null, null)]
    public void Codes_are_normalised(string? raw, string? expected) =>
        Assert.Equal(expected, CareLevelCodes.Normalize(raw));
}

/// <summary>Honest badges and the ticks / crosses list.</summary>
public class CareLevelBadgeTests
{
    private static readonly Guid Iron = Guid.NewGuid();
    private static readonly Guid Wash = Guid.NewGuid();

    [Fact]
    public void Share_counts_each_order_once_per_service()
    {
        var o1 = Guid.NewGuid(); var o2 = Guid.NewGuid(); var o3 = Guid.NewGuid();
        var shares = CareLevelBadge.Shares(new[]
        {
            (o1, Iron, "premium"), (o1, Iron, "premium"), // two premium lines, one order
            (o2, Iron, "Premium"),                        // codes are normalised
            (o3, Iron, "regular"),
            (o3, Wash, "express"),                        // other service: its own share
            (Guid.NewGuid(), Iron, "gold"),               // unknown code ignored
        });
        Assert.Equal(2.0 / 3, shares[(Iron, "premium")], 6);
        Assert.Equal(1.0 / 3, shares[(Iron, "regular")], 6);
        Assert.Equal(1.0, shares[(Wash, "express")]);
        Assert.False(shares.ContainsKey((Iron, "express")));
    }

    [Fact]
    public void Mixed_levels_in_one_order_count_for_each()
    {
        var o1 = Guid.NewGuid();
        var shares = CareLevelBadge.Shares(new[] { (o1, Iron, "premium"), (o1, Iron, "regular") });
        Assert.Equal(1.0, shares[(Iron, "premium")]);
        Assert.Equal(1.0, shares[(Iron, "regular")]);
    }

    [Fact]
    public void No_orders_no_shares() => Assert.Empty(CareLevelBadge.Shares(Array.Empty<(Guid, Guid, string)>()));

    [Theory]
    [InlineData(true, "Recommended", true, 0.51, "Most chosen")]  // data says so
    [InlineData(true, "Recommended", true, 0.50, "Recommended")]  // exactly half is not "most"
    [InlineData(true, "Recommended", true, null, "Recommended")]  // no data yet
    [InlineData(false, "Recommended", true, 0.20, null)]
    [InlineData(false, null, true, 0.80, "Most chosen")]          // automatic badge needs no text
    [InlineData(true, "Recommended", false, 0.90, "Recommended")] // automatic off: admin text only
    [InlineData(true, "  ", false, null, null)]
    public void Effective_badge(bool show, string? text, bool auto, double? share, string? expected) =>
        Assert.Equal(expected, CareLevelBadge.Effective(show, text, auto, share));

    [Theory]
    [InlineData("ribbon", "ribbon")]
    [InlineData(" Label ", "label")]
    [InlineData("NONE", "none")]
    [InlineData("banner", null)]
    [InlineData(null, null)]
    public void Badge_style_is_normalised(string? raw, string? expected) =>
        Assert.Equal(expected, CareLevelBadgeStyle.Normalize(raw));

    [Fact]
    public void Default_badges_regular_none_premium_recommended_express_fastest()
    {
        Assert.Null(CareLevelBadge.DefaultFor("regular"));
        Assert.Equal("Recommended", CareLevelBadge.DefaultFor("premium"));
        Assert.Equal("Fastest · 24 hrs", CareLevelBadge.DefaultFor("express"));
    }

    [Theory]
    [InlineData("care_level_prompt")]
    [InlineData("care_no_ironing_reminder")]
    public void Booking_question_settings_are_public(string key) =>
        Assert.Contains(key, PublicConfigPolicy.Keys);

    [Fact]
    public void Features_round_trip_and_bad_json_is_empty()
    {
        var json = CareLevelFeatures.Serialize(new[]
        {
            new Application.DTOs.Service.CareLevelFeatureDto(" Steam press ", true),
            new Application.DTOs.Service.CareLevelFeatureDto("", false),
            new Application.DTOs.Service.CareLevelFeatureDto("Hangers", false),
        });
        Assert.Equal(new[] { ("Steam press", true), ("Hangers", false) },
            CareLevelFeatures.Parse(json).Select(f => (f.Label, f.Included)));
        Assert.Null(CareLevelFeatures.Serialize(null));
        Assert.Empty(CareLevelFeatures.Parse("not json"));
        Assert.Empty(CareLevelFeatures.Parse(null));
    }
}

/// <summary>Care levels against a real Postgres with every migration applied.</summary>
[Collection("pg")]
public class CareLevelDbTests
{
    private static readonly Guid SteamPressId = Guid.Parse("60000000-0000-0000-0000-000000000002");
    private static readonly Guid ShirtId = Guid.Parse("70000000-0000-0002-0000-000000000001");
    private readonly PostgresFixture _pg;

    public CareLevelDbTests(PostgresFixture pg) => _pg = pg;

    // ── Migration seed ──────────────────────────────────────────────────────

    [Fact]
    public async Task Migration_turns_care_levels_on_for_ironing_only()
    {
        await using var db = _pg.NewContext();
        var iron = await db.Services.Include(s => s.Treatments).FirstAsync(s => s.Id == SteamPressId);
        Assert.True(iron.CareLevelsEnabled);
        Assert.Equal("Steam Press", iron.Name); // internal key unchanged
        Assert.Equal("Ironing (Steam Press)", iron.DisplayName);

        var levels = iron.Treatments.Where(t => t.Code != null).OrderBy(t => t.SortOrder).ToList();
        Assert.Equal(new[] { "regular", "premium", "express" }, levels.Select(l => l.Code));
        Assert.Equal(new[] { "Regular", "Premium", "Premium Express" }, levels.Select(l => l.Name));
        Assert.Equal(new[] { 0.80m, 1.15m, 1.70m }, levels.Select(l => l.PriceMultiplier));
        Assert.Equal(new int?[] { 48, 48, 24 }, levels.Select(l => l.TurnaroundHours));
        Assert.Equal(new[] { 1m, 2m, 2m }, levels.Select(l => l.CoinMultiplier));
        Assert.Equal(new[] { false, true, false }, levels.Select(l => l.IsDefault));
        Assert.Equal("Recommended", levels[1].BadgeText); // a claim only data may make
        Assert.True(levels[1].ShowBadge);
        Assert.Null(levels[0].BadgeText);                  // Regular: no badge
        Assert.Equal("Fastest · 24 hrs", levels[2].BadgeText);
        Assert.True(levels[2].ShowBadge);
        Assert.Equal("ribbon", iron.BadgeStyle);
        Assert.Equal("Dry iron, folded", levels[0].Benefits);
        Assert.Equal(
            new[] { ("Dry iron", true), ("Folded", true), ("Steam press", false), ("Hangers", false) },
            CareLevelFeatures.Parse(levels[0].FeaturesJson).Select(f => (f.Label, f.Included)));
        Assert.Equal(4, CareLevelFeatures.Parse(levels[1].FeaturesJson).Count(f => f.Included));
        Assert.Equal(new[] { "Everything in Premium", "Ready in 24 hrs" },
            CareLevelFeatures.Parse(levels[2].FeaturesJson).Select(f => f.Label));

        var others = await db.Services.Where(s => s.Id != SteamPressId && s.CareLevelsEnabled).CountAsync();
        Assert.Equal(0, others);
    }

    [Fact]
    public async Task Public_catalogue_adds_levels_without_touching_old_fields()
    {
        await using var db = _pg.NewContext();
        var iron = await db.Services.AsNoTracking()
            .Include(s => s.GarmentTypes)
            .Include(s => s.Treatments).ThenInclude(t => t.ItemPrices)
            .FirstAsync(s => s.Id == SteamPressId);
        var dto = ServiceCatalogMapper.ToDto(iron);

        Assert.Equal("Steam Press", dto.Name);
        Assert.Equal(19m, dto.PricePerPiece);
        Assert.Empty(dto.Treatments); // care levels never leak into the 1.0 field
        var shirt = dto.GarmentTypes.First(g => g.Id == ShirtId);
        Assert.Equal(19m, shirt.PriceOverride); // legacy price unchanged
        Assert.Equal(15m, shirt.CarePrices!["regular"]);
        Assert.Equal(22m, shirt.CarePrices["premium"]);
        Assert.Equal(32m, shirt.CarePrices["express"]);

        Assert.True(dto.CareLevelsEnabled);
        Assert.Equal("Ironing (Steam Press)", dto.DisplayName);
        Assert.Equal(3, dto.CareLevels!.Count);
        var premium = dto.CareLevels.Single(l => l.Code == "premium");
        Assert.True(premium.IsDefault);
        Assert.Equal("Recommended", premium.BadgeText);
        Assert.Equal("Fastest · 24 hrs", dto.CareLevels.Single(l => l.Code == "express").BadgeText);
        Assert.Null(dto.CareLevels.Single(l => l.Code == "regular").BadgeText);
        Assert.Equal("ribbon", dto.BadgeStyle);
        Assert.Equal(15m, dto.CareLevels.Single(l => l.Code == "regular").FromPrice);
        var regular = dto.CareLevels.Single(l => l.Code == "regular");
        Assert.Contains(regular.Features!, f => f.Label == "Steam press" && !f.Included);
        Assert.Null(regular.ImageUrl);

        var dryClean = await db.Services.AsNoTracking().Include(s => s.GarmentTypes)
            .Include(s => s.Treatments).ThenInclude(t => t.ItemPrices)
            .FirstAsync(s => s.Name == "Dry Clean");
        var dc = ServiceCatalogMapper.ToDto(dryClean);
        Assert.False(dc.CareLevelsEnabled);
        Assert.Empty(dc.CareLevels!);
        Assert.All(dc.GarmentTypes, g => Assert.Null(g.CarePrices));
    }

    // ── Line pricing ────────────────────────────────────────────────────────

    [Fact]
    public async Task No_level_sent_is_charged_todays_price_not_regular()
    {
        await using var db = _pg.NewContext();
        var (svc, shirt) = await IronAndShirtAsync(db);
        var r = new CareLevelResolver(db);

        var legacy = await r.QuoteAsync(svc, shirt, null, null, null);
        Assert.Equal(19m, legacy.PricePerPiece);
        Assert.Null(legacy.CareLevelCode);
        Assert.Equal(1m, legacy.CoinMultiplier);

        Assert.Equal(15m, (await r.QuoteAsync(svc, shirt, "regular", null, null)).PricePerPiece);
        Assert.Equal(22m, (await r.QuoteAsync(svc, shirt, "premium", null, null)).PricePerPiece);
        var express = await r.QuoteAsync(svc, shirt, "express", null, null);
        Assert.Equal(32m, express.PricePerPiece);
        Assert.Equal("Premium Express", express.TreatmentName);
        Assert.Equal(2m, express.CoinMultiplier);

        // Line without a level uses the order's level (rider-count orders).
        Assert.Equal(15m, (await r.QuoteAsync(svc, shirt, null, null, "regular")).PricePerPiece);
        // A level id sent as the treatment works too.
        var premiumId = (await r.LevelsForAsync(svc)).Single(l => l.Code == "premium").Id;
        Assert.Equal(22m, (await r.QuoteAsync(svc, shirt, null, premiumId, null)).PricePerPiece);
    }

    [Fact]
    public async Task Level_is_ignored_for_services_without_care_levels()
    {
        await using var db = _pg.NewContext();
        var dryClean = await db.Services.FirstAsync(s => s.Name == "Dry Clean");
        var item = await db.GarmentTypes.FirstAsync(g => g.ServiceId == dryClean.Id);
        var q = await new CareLevelResolver(db).QuoteAsync(dryClean, item, "premium", null, "premium");
        Assert.Equal(item.PriceOverride ?? dryClean.PricePerPiece, q.PricePerPiece);
        Assert.Null(q.CareLevelCode);
    }

    // ── Admin ───────────────────────────────────────────────────────────────

    [Fact]
    public async Task Admin_edits_levels_and_overrides_one_item_price()
    {
        var (serviceId, shirtId, _) = await NewServiceAsync();
        await using var db = _pg.NewContext();
        var admin = new CareLevelAdminService(db, new MemoryCache(new MemoryCacheOptions()));

        var before = (await admin.GetAsync(serviceId)).Value!;
        Assert.False(before.CareLevelsEnabled);
        Assert.All(before.Levels, l => Assert.Null(l.Id)); // defaults offered, nothing saved

        var saved = (await admin.UpdateAsync(serviceId, EnableRequest(premiumMultiplier: 1.20m))).Value!;
        Assert.True(saved.CareLevelsEnabled);
        Assert.Single(saved.Levels, l => l.IsDefault && l.Code == "premium");
        var shirt = saved.Items.Single(i => i.GarmentTypeId == shirtId);
        Assert.Equal(23m, shirt.Prices.Single(p => p.Code == "premium").Price); // 19 × 1.20 = 22.8

        var withOverride = (await admin.SetItemPriceAsync(serviceId, "premium", shirtId, new SetCareItemPriceRequest(25m))).Value!;
        var p = withOverride.Items.Single(i => i.GarmentTypeId == shirtId).Prices.Single(x => x.Code == "premium");
        Assert.Equal(23m, p.ComputedPrice);
        Assert.Equal(25m, p.OverridePrice);
        Assert.Equal(25m, p.Price);

        await using (var db2 = _pg.NewContext())
        {
            var svc = await db2.Services.FirstAsync(s => s.Id == serviceId);
            var g = await db2.GarmentTypes.FirstAsync(x => x.Id == shirtId);
            Assert.Equal(25m, (await new CareLevelResolver(db2).QuoteAsync(svc, g, "premium", null, null)).PricePerPiece);
        }

        var cleared = (await admin.SetItemPriceAsync(serviceId, "premium", shirtId, new SetCareItemPriceRequest(null))).Value!;
        Assert.Equal(23m, cleared.Items.Single(i => i.GarmentTypeId == shirtId).Prices.Single(x => x.Code == "premium").Price);

        // Switching off: back to one price for every client.
        await admin.UpdateAsync(serviceId, EnableRequest(enabled: false));
        await using var db3 = _pg.NewContext();
        var off = await db3.Services.FirstAsync(s => s.Id == serviceId);
        var shirt3 = await db3.GarmentTypes.FirstAsync(x => x.Id == shirtId);
        Assert.Equal(19m, (await new CareLevelResolver(db3).QuoteAsync(off, shirt3, "premium", null, null)).PricePerPiece);
    }

    [Fact]
    public async Task Admin_rejects_bad_values()
    {
        var (serviceId, _, _) = await NewServiceAsync();
        await using var db = _pg.NewContext();
        var admin = new CareLevelAdminService(db, new MemoryCache(new MemoryCacheOptions()));
        Assert.False((await admin.UpdateAsync(serviceId, EnableRequest(premiumMultiplier: 0m))).IsSuccess);
        var badCode = new UpdateCareLevelsRequest(true, null, new List<UpdateCareLevelRequest>
        {
            new("gold", "Gold", null, 2m, 24, 1m, true, null, false),
        });
        Assert.False((await admin.UpdateAsync(serviceId, badCode)).IsSuccess);
    }

    [Fact]
    public async Task Admin_saves_features_picture_and_automatic_badge()
    {
        var (serviceId, _, _) = await NewServiceAsync();
        await using var db = _pg.NewContext();
        var admin = new CareLevelAdminService(db, new MemoryCache(new MemoryCacheOptions()));

        var before = (await admin.GetAsync(serviceId)).Value!;
        var premiumDefault = before.Levels.Single(l => l.Code == "premium");
        Assert.Equal("Recommended", premiumDefault.BadgeText);
        Assert.Contains(premiumDefault.Features!, f => f.Label == "Steam press" && f.Included);

        // Saving without features (older admin) fills the defaults for new rows.
        await admin.UpdateAsync(serviceId, EnableRequest());
        var req = EnableRequest();
        req.Levels[0] = req.Levels[0] with
        {
            Features = new() { new("Dry iron", true), new("Steam press", false) },
            ImageUrl = "https://cdn.example.com/regular.jpg",
        };
        req.Levels[1] = req.Levels[1] with { AutoMostChosen = true };
        var saved = (await admin.UpdateAsync(serviceId, req)).Value!;
        var regular = saved.Levels.Single(l => l.Code == "regular");
        Assert.Equal(new[] { ("Dry iron", true), ("Steam press", false) }, regular.Features!.Select(f => (f.Label, f.Included)));
        Assert.Equal("https://cdn.example.com/regular.jpg", regular.ImageUrl);
        Assert.True(saved.Levels.Single(l => l.Code == "premium").AutoMostChosen);
        Assert.Equal(2, saved.Levels.Single(l => l.Code == "express").Features!.Count); // defaults kept

        var bad = EnableRequest();
        bad.Levels[0] = bad.Levels[0] with { ImageUrl = "javascript:alert(1)" };
        Assert.False((await admin.UpdateAsync(serviceId, bad)).IsSuccess);
    }

    [Fact]
    public async Task Admin_sets_badge_style_and_older_admin_keeps_it()
    {
        var (serviceId, _, _) = await NewServiceAsync();
        await using var db = _pg.NewContext();
        var cache = new MemoryCache(new MemoryCacheOptions());
        var admin = new CareLevelAdminService(db, cache);

        var before = (await admin.GetAsync(serviceId)).Value!;
        Assert.Equal("ribbon", before.BadgeStyle);
        Assert.Equal("Fastest · 24 hrs", before.Levels.Single(l => l.Code == "express").BadgeText);
        Assert.True(before.Levels.Single(l => l.Code == "express").ShowBadge);
        Assert.Null(before.Levels.Single(l => l.Code == "regular").BadgeText);

        var label = (await admin.UpdateAsync(serviceId, EnableRequest() with { BadgeStyle = "Label" })).Value!;
        Assert.Equal("label", label.BadgeStyle);
        // An older admin build sends no style: the saved one stays.
        Assert.Equal("label", (await admin.UpdateAsync(serviceId, EnableRequest())).Value!.BadgeStyle);
        Assert.Equal("none", (await admin.UpdateAsync(serviceId, EnableRequest() with { BadgeStyle = "none" })).Value!.BadgeStyle);
        Assert.False((await admin.UpdateAsync(serviceId, EnableRequest() with { BadgeStyle = "banner" })).IsSuccess);

        await using var db2 = _pg.NewContext();
        var svc = await db2.Services.AsNoTracking().Include(s => s.GarmentTypes)
            .Include(s => s.Treatments).ThenInclude(t => t.ItemPrices).FirstAsync(s => s.Id == serviceId);
        Assert.Equal("none", ServiceCatalogMapper.ToDto(svc).BadgeStyle);
    }

    [Fact]
    public async Task Most_chosen_badge_follows_last_30_days_of_orders()
    {
        var (serviceId, _, _) = await NewServiceAsync();
        await using (var db = _pg.NewContext())
        {
            var admin = new CareLevelAdminService(db, new MemoryCache(new MemoryCacheOptions()));
            var req = EnableRequest();
            req.Levels[0] = req.Levels[0] with { AutoMostChosen = true };
            req.Levels[1] = req.Levels[1] with { AutoMostChosen = true };
            await admin.UpdateAsync(serviceId, req);
        }

        // Book on ironing, then move the lines to the test service so other
        // tests' orders don't count.
        var (userId, addressId) = await NewCustomerAsync();
        var ids = new List<Guid>();
        foreach (var level in new[] { "regular", "regular", "premium" })
        {
            await using var db = _pg.NewContext();
            var r = await NewOrderService(db).CreateOrderAsync(userId, Booking(addressId,
                new OrderItemRequest(SteamPressId, ShirtId, 1, CareLevel: level)));
            Assert.True(r.IsSuccess, r.Error);
            ids.Add(r.Value!.Id);
        }
        await using (var db = _pg.NewContext())
        {
            await db.OrderItems.Where(i => ids.Contains(i.OrderId))
                .ExecuteUpdateAsync(u => u.SetProperty(i => i.ServiceId, serviceId));
            // An old order outside the window doesn't count.
            await db.Orders.Where(o => o.Id == ids[2])
                .ExecuteUpdateAsync(u => u.SetProperty(o => o.CreatedAt, DateTime.UtcNow.AddDays(-31)));
        }

        await using var read = _pg.NewContext();
        var shares = await CareLevelBadge.LoadSharesAsync(read, null, DateTime.UtcNow);
        Assert.Equal(1.0, shares[(serviceId, "regular")]);
        Assert.False(shares.ContainsKey((serviceId, "premium")));

        var svc = await read.Services.AsNoTracking().Include(s => s.GarmentTypes)
            .Include(s => s.Treatments).ThenInclude(t => t.ItemPrices).FirstAsync(s => s.Id == serviceId);
        var dto = ServiceCatalogMapper.ToDto(svc, shares);
        Assert.Equal("Most chosen", dto.CareLevels!.Single(l => l.Code == "regular").BadgeText);
        // Premium isn't over half (its order is too old): it keeps its own text.
        Assert.Equal("Recommended", dto.CareLevels!.Single(l => l.Code == "premium").BadgeText);
    }

    // ── Orders end to end (OrderService) ────────────────────────────────────

    [Fact]
    public async Task Booking_stores_level_name_and_price_per_line()
    {
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var svc = NewOrderService(db);

        var r = await svc.CreateOrderAsync(userId, Booking(addressId,
            new OrderItemRequest(SteamPressId, ShirtId, 2, CareLevel: "premium")));
        Assert.True(r.IsSuccess, r.Error);
        var order = await db.Orders.AsNoTracking().Include(o => o.Items).FirstAsync(o => o.Id == r.Value!.Id);
        var line = Assert.Single(order.Items);
        Assert.Equal("premium", line.CareLevelCode);
        Assert.Equal("Premium", line.TreatmentName);
        Assert.Equal(22m, line.PricePerPiece);
        Assert.Equal(44m, line.Subtotal);
        Assert.Equal(2m, line.CoinMultiplier);
        Assert.Equal("premium", order.CareLevelCode);
        Assert.Equal(48, order.CareTurnaroundHours);
        Assert.False(order.IsExpressDelivery);
        Assert.Equal("premium", r.Value!.CareLevelCode);
        Assert.Equal("premium", r.Value.Items.Single().CareLevelCode);
    }

    [Fact]
    public async Task Old_app_booking_without_level_keeps_todays_price()
    {
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var r = await NewOrderService(db).CreateOrderAsync(userId, Booking(addressId,
            new OrderItemRequest(SteamPressId, ShirtId, 3)));
        Assert.True(r.IsSuccess, r.Error);
        var order = await db.Orders.AsNoTracking().Include(o => o.Items).FirstAsync(o => o.Id == r.Value!.Id);
        Assert.Equal(19m, order.Items.Single().PricePerPiece);
        Assert.Null(order.Items.Single().CareLevelCode);
        Assert.Equal(1m, order.Items.Single().CoinMultiplier);
        Assert.Null(order.CareLevelCode);
        Assert.Null(order.CareTurnaroundHours);
    }

    [Fact]
    public async Task Premium_express_is_express_with_no_extra_surcharge_and_24h()
    {
        await SetConfigAsync("express_charge_percent", "50");
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var r = await NewOrderService(db).CreateOrderAsync(userId, Booking(addressId,
            new OrderItemRequest(SteamPressId, ShirtId, 10, CareLevel: "express")));
        Assert.True(r.IsSuccess, r.Error);
        var order = await db.Orders.AsNoTracking().Include(o => o.Items).FirstAsync(o => o.Id == r.Value!.Id);
        Assert.Equal(32m, order.Items.Single().PricePerPiece);
        Assert.True(order.IsExpressDelivery);
        Assert.Equal(24, order.CareTurnaroundHours);
        // Express speed is in the level price; only any min-order top-up could be surcharged.
        Assert.Equal(CareLevelPricing.ExpressChargeBase(order.SubTotal, 320m) * 0.5m, order.ExpressCharge);
    }

    [Fact]
    public async Task Rider_count_uses_booked_level_and_can_switch_at_the_door()
    {
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var svc = NewOrderService(db);

        // Booked without items, Premium for the whole pickup.
        var booked = await svc.CreateOrderAsync(userId, Booking(addressId) with { CareLevel = "premium" });
        Assert.True(booked.IsSuccess, booked.Error);
        Assert.True(booked.Value!.IsAwaitingCount);
        Assert.Equal("premium", booked.Value.CareLevelCode);
        Assert.Equal("Premium", booked.Value.CareLevelName);

        // Old rider build: lines without a level → customer's Premium.
        var counted = await svc.UpdateOrderItemsAsync(booked.Value.Id,
            new List<OrderItemRequest> { new(SteamPressId, ShirtId, 3) });
        Assert.True(counted.IsSuccess, counted.Error);
        Assert.Equal(22m, counted.Value!.Items.Single().PricePerPiece);
        Assert.Equal("premium", counted.Value.Items.Single().CareLevelCode);

        // Customer switches to Regular at the door.
        var switched = await svc.UpdateOrderItemsAsync(booked.Value.Id,
            new List<OrderItemRequest> { new(SteamPressId, ShirtId, 3) }, "regular");
        Assert.True(switched.IsSuccess, switched.Error);
        Assert.Equal(15m, switched.Value!.Items.Single().PricePerPiece);
        Assert.Equal("regular", switched.Value.CareLevelCode);
        Assert.Equal(48, switched.Value.CareTurnaroundHours);
    }

    [Fact]
    public async Task Legacy_rider_count_order_stays_at_todays_price()
    {
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var svc = NewOrderService(db);
        var booked = await svc.CreateOrderAsync(userId, Booking(addressId));
        Assert.True(booked.IsSuccess, booked.Error);
        Assert.Null(booked.Value!.CareLevelCode);
        var counted = await svc.UpdateOrderItemsAsync(booked.Value.Id,
            new List<OrderItemRequest> { new(SteamPressId, ShirtId, 2) });
        Assert.Equal(19m, counted.Value!.Items.Single().PricePerPiece);
        Assert.Null(counted.Value.Items.Single().CareLevelCode);
    }

    [Fact]
    public async Task Delivery_awards_level_coins()
    {
        await using var db = _pg.NewContext();
        var cfg = await db.AppConfigs.AsNoTracking().ToDictionaryAsync(c => c.Key, c => c.Value);
        var pct = decimal.Parse(cfg.GetValueOrDefault("coin_earn_percent", "1"), System.Globalization.CultureInfo.InvariantCulture);
        var cpr = int.Parse(cfg.GetValueOrDefault("coins_per_rupee", "10"));

        async Task<int> DeliverAsync(decimal coinMultiplier)
        {
            var s = await _pg.SeedOrderAsync(OrderStatus.OutForDelivery, ("Steam Press", "clothes", "Shirt", 4));
            await using var d = _pg.NewContext();
            var o = await d.Orders.Include(x => x.Items).FirstAsync(x => x.Id == s.OrderId);
            foreach (var i in o.Items) { i.CoinMultiplier = coinMultiplier; i.CareLevelCode = coinMultiplier > 1 ? "premium" : null; }
            o.TotalAmount = 400m;
            await d.SaveChangesAsync();
            var r = await NewOrderService(d).UpdateOrderStatusAsync(s.OrderId, "Delivered");
            Assert.True(r.IsSuccess, r.Error);
            return r.Value!.CoinsEarned;
        }

        Assert.Equal(CareLevelPricing.CoinsEarned(400m, pct, cpr), await DeliverAsync(1m));
        Assert.Equal(CareLevelPricing.CoinsEarned(400m, pct, cpr, 2m), await DeliverAsync(2m));
        Assert.Equal(2 * CareLevelPricing.CoinsEarned(400m, pct, cpr), CareLevelPricing.CoinsEarned(400m, pct, cpr, 2m));
    }

    [Fact]
    public async Task Preview_matches_the_placed_bill_including_minimum_order_top_up()
    {
        await SetConfigAsync("min_order_value", "299");
        var (userId, addressId) = await NewCustomerAsync();
        await using (var db0 = _pg.NewContext())
        {
            var u = await db0.Users.FirstAsync(x => x.Id == userId);
            u.CoinBalance = 1000;
            await db0.SaveChangesAsync();
        }
        var pantId = Guid.Parse("70000000-0000-0002-0000-000000000002");
        var request = Booking(addressId,
            new OrderItemRequest(SteamPressId, ShirtId, 3),
            new OrderItemRequest(SteamPressId, pantId, 1)) with { CoinsToRedeem = 100 };

        await using var db = _pg.NewContext();
        var svc = NewOrderService(db);
        var ordersBefore = await db.Orders.CountAsync(o => o.UserId == userId);

        var preview = await svc.PreviewOrderAsync(userId, request);
        Assert.True(preview.IsSuccess, preview.Error);
        var p = preview.Value!;
        Assert.Equal(76m, p.ItemsSubtotal);          // 3 × ₹19 + 1 × ₹19
        Assert.Equal(299m, p.MinOrderValue);
        Assert.Equal(223m, p.MinOrderTopUp);
        Assert.Equal(299m, p.SubTotal);             // discounts run on the raised amount
        Assert.Equal(4, p.Lines.Sum(l => l.Quantity));

        // Nothing saved or redeemed by the preview.
        await using (var check = _pg.NewContext())
        {
            Assert.Equal(ordersBefore, await check.Orders.CountAsync(o => o.UserId == userId));
            Assert.Equal(1000, (await check.Users.FirstAsync(x => x.Id == userId)).CoinBalance);
        }

        // Placing the same order charges exactly the previewed bill.
        await using var db2 = _pg.NewContext();
        var placed = await NewOrderService(db2).CreateOrderAsync(userId, request);
        Assert.True(placed.IsSuccess, placed.Error);
        Assert.Equal(p.SubTotal, placed.Value!.SubTotal);
        Assert.Equal(p.CoinDiscount, placed.Value.CoinDiscount);
        Assert.Equal(p.TotalAmount, placed.Value.TotalAmount);
        Assert.True(p.CoinDiscount > 0);

        await SetConfigAsync("min_order_value", "0");
    }

    [Fact]
    public async Task Preview_prices_care_levels_like_booking()
    {
        var (userId, addressId) = await NewCustomerAsync();
        await using var db = _pg.NewContext();
        var r = await NewOrderService(db).PreviewOrderAsync(userId, Booking(addressId,
            new OrderItemRequest(SteamPressId, ShirtId, 2, CareLevel: "express")));
        Assert.True(r.IsSuccess, r.Error);
        Assert.Equal(64m, r.Value!.ItemsSubtotal);
        Assert.Equal("express", r.Value.CareLevelCode);
        Assert.Equal(24, r.Value.CareTurnaroundHours);
        Assert.True(r.Value.IsExpressDelivery);
        Assert.Equal("Premium Express", r.Value.Lines.Single().CareLevelName);
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private static async Task<(Service, GarmentType)> IronAndShirtAsync(AppDbContext db) =>
        (await db.Services.FirstAsync(s => s.Id == SteamPressId), await db.GarmentTypes.FirstAsync(g => g.Id == ShirtId));

    private static UpdateCareLevelsRequest EnableRequest(bool enabled = true, decimal premiumMultiplier = 1.15m) =>
        new(enabled, "Ironing (Test)", new List<UpdateCareLevelRequest>
        {
            new("regular", "Regular", "Dry iron, folded", 0.80m, 48, 1m, false, null, false),
            new("premium", "Premium", "Steam press", premiumMultiplier, 48, 2m, true, "Recommended", true),
            new("express", "Premium Express", "Ready in 24 hrs", 1.70m, 24, 2m, false, null, false),
        });

    private async Task<(Guid ServiceId, Guid ShirtId, Guid SareeId)> NewServiceAsync()
    {
        await using var db = _pg.NewContext();
        var s = new Service { Id = Guid.NewGuid(), Name = "Test Iron " + Guid.NewGuid().ToString("N")[..6], Category = "clothes", PricePerPiece = 19, IsActive = false };
        var shirt = new GarmentType { Id = Guid.NewGuid(), ServiceId = s.Id, Name = "Shirt", PriceOverride = 19, SortOrder = 1 };
        var saree = new GarmentType { Id = Guid.NewGuid(), ServiceId = s.Id, Name = "Saree", PriceOverride = 59, SortOrder = 2 };
        db.Services.Add(s);
        db.GarmentTypes.AddRange(shirt, saree);
        await db.SaveChangesAsync();
        return (s.Id, shirt.Id, saree.Id);
    }

    private async Task<(Guid UserId, Guid AddressId)> NewCustomerAsync()
    {
        await using var db = _pg.NewContext();
        var u = Guid.NewGuid();
        var tag = u.ToString("N");
        db.Users.Add(new User
        {
            Id = u, FirebaseUid = "care-" + tag, Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Care Customer", ReferralCode = tag[..8].ToUpperInvariant(),
        });
        var a = new Address { Id = Guid.NewGuid(), UserId = u, Label = "Home", AddressLine1 = "1 Test Rd", City = "Navi Mumbai", Pincode = "400706" };
        db.Addresses.Add(a);
        await db.SaveChangesAsync();
        return (u, a.Id);
    }

    private async Task SetConfigAsync(string key, string value)
    {
        await using var db = _pg.NewContext();
        var row = await db.AppConfigs.FirstOrDefaultAsync(c => c.Key == key);
        if (row == null) db.AppConfigs.Add(new AppConfig { Id = Guid.NewGuid(), Key = key, Value = value, IsActive = true });
        else row.Value = value;
        await db.SaveChangesAsync();
    }

    private static CreateOrderRequest Booking(Guid addressId, params OrderItemRequest[] items) =>
        new(addressId, null, null, items.ToList(), false, null, 0, IsUrgent: true);

    private static OrderService NewOrderService(AppDbContext db) => new(
        new OrderRepository(db),
        new Repository<Service>(db),
        new Repository<GarmentType>(db),
        new Repository<PickupSlot>(db),
        new Repository<User>(db),
        new Repository<CoinsLedger>(db),
        NullObject<IFirestoreService>.Create(),
        NullObject<INotificationService>.Create(),
        NullObject<IReferralService>.Create(),
        NullObject<IRealtimePusher>.Create(),
        new WalletService(db, NullLogger<WalletService>.Instance),
        NullObject<IRewardsService>.Create(),
        db,
        new MapperConfiguration(c => c.AddProfile<MappingProfile>()).CreateMapper(),
        new ConfigurationBuilder().Build(),
        NullLogger<OrderService>.Instance,
        new GarmentService(db));
}

/// <summary>Do-nothing implementation of any interface (completed tasks, default values).</summary>
public class NullObject<T> : DispatchProxy where T : class
{
    public static T Create() => DispatchProxy.Create<T, NullObject<T>>();

    protected override object? Invoke(MethodInfo? method, object?[]? args)
    {
        var rt = method!.ReturnType;
        if (rt == typeof(void)) return null;
        if (rt == typeof(Task)) return Task.CompletedTask;
        if (rt.IsGenericType && rt.GetGenericTypeDefinition() == typeof(Task<>))
        {
            var t = rt.GetGenericArguments()[0];
            var value = t.IsValueType ? Activator.CreateInstance(t) : null;
            return typeof(Task).GetMethod(nameof(Task.FromResult))!.MakeGenericMethod(t).Invoke(null, new[] { value });
        }
        return rt.IsValueType ? Activator.CreateInstance(rt) : null;
    }
}
