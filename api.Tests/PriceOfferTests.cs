using Pezvo.API.Application.Services.PriceOffers;

public class PriceOfferTests
{
    static readonly Guid Iron = Guid.NewGuid();
    static readonly Guid Shirt = Guid.NewGuid();
    static readonly Guid Saree = Guid.NewGuid();
    // 10 Jan 2027, 12:00 India time.
    static readonly DateTime Noon = new(2027, 1, 10, 6, 30, 0, DateTimeKind.Utc);

    static PriceOffer Offer(decimal value = 25, string kind = "percent", string starts = "2027-01-01",
        string ends = "2027-01-31", List<string>? levels = null, List<Guid>? items = null) => new()
    {
        Id = Guid.NewGuid(), Name = "New Year sale", ServiceId = Iron, Kind = kind, Value = value,
        Starts = starts, Ends = ends, Levels = levels ?? new(), GarmentIds = items ?? new(),
    };

    [Theory]
    [InlineData(15, 11)] // 11.25 → 11: rounded down, never less than the % promised
    [InlineData(22, 16)] // 16.5 → 16
    [InlineData(32, 24)]
    public void Percent_offer_rounds_down(decimal list, decimal expected) =>
        Assert.Equal(expected, PriceOfferRules.Best(new[] { Offer() }, list, Iron, Shirt, "premium", Noon).Price);

    [Fact]
    public void Flat_offer_never_goes_below_one_rupee()
    {
        Assert.Equal(17m, PriceOfferRules.PriceAfter(Offer(5, "flat"), 22));
        Assert.Equal(1m, PriceOfferRules.PriceAfter(Offer(50, "flat"), 22));
    }

    [Fact]
    public void Dates_are_inclusive_in_india_time()
    {
        var o = Offer(starts: "2027-01-10", ends: "2027-01-10");
        // 9 Jan 18:29 UTC = 9 Jan 23:59 IST: not yet.
        Assert.False(PriceOfferRules.IsLive(o, new DateTime(2027, 1, 9, 18, 29, 0, DateTimeKind.Utc)));
        // 9 Jan 18:31 UTC = 10 Jan 00:01 IST: live all day.
        Assert.True(PriceOfferRules.IsLive(o, new DateTime(2027, 1, 9, 18, 31, 0, DateTimeKind.Utc)));
        Assert.True(PriceOfferRules.IsLive(o, new DateTime(2027, 1, 10, 18, 29, 0, DateTimeKind.Utc)));
        Assert.False(PriceOfferRules.IsLive(o, new DateTime(2027, 1, 10, 18, 31, 0, DateTimeKind.Utc)));
    }

    [Fact]
    public void Switched_off_or_undated_offers_never_apply()
    {
        var off = Offer(); off.Active = false;
        Assert.Null(PriceOfferRules.Best(new[] { off }, 22, Iron, Shirt, "premium", Noon).Offer);
        Assert.Null(PriceOfferRules.Best(new[] { Offer(ends: "") }, 22, Iron, Shirt, "premium", Noon).Offer);
    }

    [Fact]
    public void Levels_and_items_limit_what_it_covers()
    {
        var premiumShirts = Offer(levels: new() { "premium" }, items: new() { Shirt });
        Assert.NotNull(PriceOfferRules.Best(new[] { premiumShirts }, 22, Iron, Shirt, "premium", Noon).Offer);
        Assert.Null(PriceOfferRules.Best(new[] { premiumShirts }, 15, Iron, Shirt, "regular", Noon).Offer);
        Assert.Null(PriceOfferRules.Best(new[] { premiumShirts }, 60, Iron, Saree, "premium", Noon).Offer);
        Assert.Null(PriceOfferRules.Best(new[] { premiumShirts }, 22, Guid.NewGuid(), Shirt, "premium", Noon).Offer);
        // A level-limited offer does not touch a line booked without a level.
        Assert.Null(PriceOfferRules.Best(new[] { premiumShirts }, 19, Iron, Shirt, null, Noon).Offer);
    }

    [Fact]
    public void One_offer_per_item_the_lower_price_wins()
    {
        var small = Offer(10);
        var big = Offer(30);
        var (price, offer) = PriceOfferRules.Best(new[] { small, big }, 20, Iron, Shirt, "premium", Noon);
        Assert.Equal(14m, price);
        Assert.Same(big, offer);
    }

    [Fact]
    public void Validation_requires_dates_name_and_a_sane_discount()
    {
        var ids = new HashSet<Guid> { Iron };
        Assert.Empty(PriceOfferRules.Validate(Offer(), ids));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(ends: ""), ids));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(starts: "2027-02-01", ends: "2027-01-01"), ids));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(95), ids));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(ends: "2027-06-30"), ids));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(), new HashSet<Guid>()));
        Assert.NotEmpty(PriceOfferRules.Validate(Offer(levels: new() { "gold" }), ids));
    }

    [Fact]
    public void Badge_defaults_from_the_discount()
    {
        Assert.Equal("25% OFF", Offer().BadgeText);
        Assert.Equal("₹5 OFF", Offer(5, "flat").BadgeText);
    }

    [Fact]
    public void Stored_json_round_trips_and_bad_json_means_no_offers()
    {
        var json = System.Text.Json.JsonSerializer.Serialize(new[] { Offer() }, PriceOfferRules.Json);
        Assert.Single(PriceOfferRules.Parse(json));
        Assert.Empty(PriceOfferRules.Parse("not json"));
        Assert.Empty(PriceOfferRules.Parse(null));
    }
}

/// <summary>The bill uses the offer: resolver against a real Postgres.</summary>
[Collection("pg")]
public class PriceOfferDbTests
{
    private static readonly Guid SteamPressId = Guid.Parse("60000000-0000-0000-0000-000000000002");
    private static readonly Guid ShirtId = Guid.Parse("70000000-0000-0002-0000-000000000001");
    private readonly Pezvo.API.Tests.PostgresFixture _pg;

    public PriceOfferDbTests(Pezvo.API.Tests.PostgresFixture pg) => _pg = pg;

    [Fact]
    public async Task Bill_charges_the_offer_and_a_count_keeps_the_booked_offer()
    {
        await using var db = _pg.NewContext();
        var svc = await Microsoft.EntityFrameworkCore.EntityFrameworkQueryableExtensions
            .FirstAsync(db.Services, s => s.Id == SteamPressId);
        var shirt = await Microsoft.EntityFrameworkCore.EntityFrameworkQueryableExtensions
            .FirstAsync(db.GarmentTypes, g => g.Id == ShirtId);
        Assert.True(svc.CareLevelsEnabled);

        var offer = new PriceOffer
        {
            Id = Guid.NewGuid(), Name = "Test sale", ServiceId = SteamPressId, Kind = "percent", Value = 25,
            Starts = "2027-01-01", Ends = "2027-01-31",
        };
        var row = new Pezvo.API.Domain.Entities.AppConfig
        {
            Id = Guid.NewGuid(), Key = PriceOfferRules.ConfigKey, ValueType = "json",
            Value = System.Text.Json.JsonSerializer.Serialize(new[] { offer }, PriceOfferRules.Json),
        };
        db.AppConfigs.Add(row);
        await db.SaveChangesAsync();
        try
        {
            var during = new DateTime(2027, 1, 20, 6, 0, 0, DateTimeKind.Utc);
            var after = new DateTime(2027, 2, 5, 6, 0, 0, DateTimeKind.Utc);
            await using var db2 = _pg.NewContext();
            var q = await new Pezvo.API.Application.Services.CareLevels.CareLevelResolver(db2, during)
                .QuoteAsync(svc, shirt, "premium", null, null);
            Assert.Equal(16m, q.PricePerPiece); // 22 − 25%, rounded down
            Assert.Equal(22m, q.ListPrice);
            Assert.Equal("Test sale", q.OfferName);

            var late = await new Pezvo.API.Application.Services.CareLevels.CareLevelResolver(db2, after)
                .QuoteAsync(svc, shirt, "premium", null, null);
            Assert.Equal(22m, late.PricePerPiece);
            Assert.Null(late.ListPrice);
        }
        finally
        {
            db.AppConfigs.Remove(row);
            await db.SaveChangesAsync();
        }
    }
}
