namespace Pezvo.API.Tests;

using Pezvo.API.Application.Services;
using Pezvo.API.Domain.Entities;

/// <summary>Pure tests for the ops list tags: area, care kind, premium counts and the job push builder.</summary>
public class OrderAreaTests
{
    private static ServiceZone Zone(string name, string? area = null, string pin = "421201", bool active = true) =>
        new() { Name = name, Area = area, Pincode = pin, City = "Kalyan", IsActive = active };

    [Theory]
    [InlineData("Dombivli East", "near station", "Dombivli East")]
    [InlineData("Kalyan", "Khadakpada", "Khadakpada")]
    [InlineData("  KALYAN ", "  khadakpada   road ", "Khadakpada Road")]
    [InlineData("Thane", null, "Thane")]          // only a generic name: use it
    [InlineData("navi mumbai", "", "Navi Mumbai")]
    public void Prefers_locality_over_generic_city(string? city, string? line2, string expected) =>
        Assert.Equal(expected, OrderArea.For(city, line2, null));

    [Fact]
    public void Falls_back_to_zone_area_then_zone_name()
    {
        Assert.Equal("Thakurli", OrderArea.For("Dombivli", null, Zone("Zone 3", "thakurli")));
        Assert.Equal("Zone 3", OrderArea.For("Kalyan", "  ", Zone("Zone 3")));
        // A real locality on the address still wins over the zone.
        Assert.Equal("Khadakpada", OrderArea.For("Kalyan", "Khadakpada", Zone("Zone 3", "Thakurli")));
    }

    [Fact]
    public void All_generic_uses_the_first_one()
    {
        Assert.Equal("Kalyan", OrderArea.For("Kalyan", "Maharashtra", Zone("Dombivli")));
    }

    [Fact]
    public void Nothing_at_all_is_null() =>
        Assert.Null(OrderArea.For(null, null, null));

    [Fact]
    public void Normalize_collapses_spaces_and_title_cases()
    {
        Assert.Equal("Dombivli East", OrderArea.Normalize("  dombivli    EAST, "));
        Assert.Null(OrderArea.Normalize("  "));
        Assert.True(OrderArea.IsGeneric("MUMBAI"));
        Assert.False(OrderArea.IsGeneric("Thakurli"));
    }

    [Fact]
    public void Zone_lookup_matches_pincode_and_prefers_active()
    {
        var zones = new List<ServiceZone>
        {
            Zone("Old", pin: "421204", active: false),
            Zone("Live", pin: "421204"),
            Zone("Other", pin: "421301"),
        };
        Assert.Equal("Live", OrderArea.ZoneFor(zones, " 421204 ")!.Name);
        Assert.Null(OrderArea.ZoneFor(zones, "400001"));
        Assert.Null(OrderArea.ZoneFor(zones, null));
    }
}

public class OrderCareKindTests
{
    [Fact]
    public void Express_delivery_or_any_express_line_is_express()
    {
        Assert.Equal("express", OrderCareKind.Compute(true, null, new[] { "regular" }));
        Assert.Equal("express", OrderCareKind.Compute(false, null, new[] { "regular", "Premium", "express" }));
        Assert.Equal("express", OrderCareKind.Compute(false, null, new[] { "premium_express" }));
    }

    [Fact]
    public void Any_premium_line_is_premium_else_regular()
    {
        Assert.Equal("premium", OrderCareKind.Compute(false, null, new[] { "regular", "premium" }));
        Assert.Equal("regular", OrderCareKind.Compute(false, null, new string?[] { "regular", null }));
        Assert.Equal("regular", OrderCareKind.Compute(false, null, Array.Empty<string?>()));
    }

    [Fact]
    public void Before_counting_the_booked_level_decides()
    {
        Assert.Equal("premium", OrderCareKind.Compute(false, "premium", Array.Empty<string?>()));
        Assert.Equal("express", OrderCareKind.Compute(false, "express", Array.Empty<string?>()));
        // Counted lines override the booked level.
        Assert.Equal("regular", OrderCareKind.Compute(false, "premium", new[] { "regular" }));
    }

    [Fact]
    public void List_tags_count_premium_and_express_pieces()
    {
        var order = new Order
        {
            Address = new Address { City = "Kalyan", AddressLine2 = "Khadakpada", Pincode = "421301" },
            Items = new List<OrderItem>
            {
                new() { CareLevelCode = "premium", Quantity = 3 },
                new() { CareLevelCode = "express", Quantity = 1 },
                new() { CareLevelCode = "regular", Quantity = 2 },
                new() { CareLevelCode = null, Quantity = 4 },
            },
        };
        var tags = OrderListTags.For(order, new List<ServiceZone>());
        Assert.Equal("express", tags.CareKind);
        Assert.Equal(4, tags.PremiumItemCount);
        Assert.Equal(10, tags.TotalItemCount);
        Assert.Equal("Khadakpada", tags.Area);
    }

    [Fact]
    public void List_tags_survive_missing_address_and_items()
    {
        var tags = OrderListTags.For(new Order { Address = null!, Items = null! }, (ServiceZone?)null);
        Assert.Equal("regular", tags.CareKind);
        Assert.Equal(0, tags.TotalItemCount);
        Assert.Null(tags.Area);
    }
}

public class NewJobPushTests
{
    [Fact]
    public void Premium_and_express_titles_and_care_data()
    {
        var p = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-1", false, "Thakurli", null, 3, "premium");
        Assert.StartsWith("★ PREMIUM pickup", p.Title);
        Assert.Equal("premium", p.Data["careKind"]);
        Assert.Equal("Thakurli", p.Data["area"]);
        Assert.Equal("new_jobs", p.Channel);

        var e = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-2", false, null, null, 0, "express");
        Assert.StartsWith("⚡ EXPRESS pickup", e.Title);
        Assert.Equal("urgent_jobs", e.Channel);
    }

    [Fact]
    public void Regular_keeps_existing_wording()
    {
        Assert.Equal("⚡ URGENT pickup available",
            NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-1", true, "A", null, 0, "regular").Title);
        var n = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-1", false, "A", null, 0, "regular");
        Assert.Equal("New pickup available", n.Title);
        Assert.Equal("Order PZV-1 · A is ready to pick up.", n.Body);
        Assert.Equal("regular", n.Data["careKind"]);
        Assert.False(n.Data.ContainsKey("test"));
    }

    [Fact]
    public void Test_alarm_uses_the_same_payload_shape()
    {
        var real = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-1", false, "A", "addr", 2, "regular");
        var test = NotificationService.BuildNewJobPush(Guid.Empty, "TEST", false, "Test", "This is only a test", 0,
            "regular", titleOverride: "Test alarm", isTest: true);
        Assert.Equal("Test alarm", test.Title);
        Assert.Equal("TEST", test.Data["orderNumber"]);
        Assert.Equal("true", test.Data["test"]);
        Assert.Equal("NewJob", test.Data["type"]);
        // Same keys as the real push (plus "test").
        Assert.Empty(real.Data.Keys.Except(test.Data.Keys));
    }
}
