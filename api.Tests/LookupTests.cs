namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Application.DTOs.Lookup;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

[Collection("pg")]
public class LookupServiceTests
{
    private readonly PostgresFixture _pg;
    public LookupServiceTests(PostgresFixture pg) => _pg = pg;

    private LookupService Lookup() => new(_pg.NewContext());

    /// <summary>Order with 2 shirts + 1 trouser line, tags generated.</summary>
    private async Task<(SeededOrder Order, GarmentOrderDto Tags)> TaggedOrderAsync()
    {
        await _pg.SetModeAsync("optional");
        var o = await _pg.SeedOrderAsync(lines: new[]
        {
            ("Wash + Iron", "clothes", (string?)"Shirt", 2),
            ("Wash + Iron", "clothes", (string?)"Trouser", 1),
        });
        await using var db = _pg.NewContext();
        var svc = new GarmentService(db);
        var lines = await db.OrderItems.Where(i => i.OrderId == o.OrderId).ToListAsync();
        var c = await svc.RecordCountAsync(o.OrderId, o.StaffId,
            new CountCheckRequest(lines.Select(l => new CountLineRequest(l.Id, l.Quantity)).ToList(), null));
        Assert.True(c.IsSuccess, c.Error);
        var g = await new GarmentService(_pg.NewContext()).GenerateAsync(o.OrderId, o.StaffId);
        Assert.True(g.IsSuccess, g.Error);
        return (o, g.Value!);
    }

    [Fact]
    public async Task Resolves_by_piece_QR_payload_and_flags_only_that_piece()
    {
        var (o, tags) = await TaggedOrderAsync();
        var target = tags.Pieces[1];

        var r = await Lookup().LookupAsync(target.Payload);

        Assert.True(r.Found, r.Message);
        Assert.Equal("piece", r.Matched!.Kind);
        Assert.Equal(target.Id, r.Matched.PieceId);
        Assert.Equal(o.OrderId, r.Order!.Id);
        Assert.Equal(o.OrderNumber, r.Order.OrderNumber);
        Assert.Equal("Test Customer", r.Order.CustomerName);
        Assert.Equal(3, r.Pieces.Count);
        Assert.Single(r.Pieces, p => p.IsMatch);
        Assert.Equal(target.Id, r.Pieces.Single(p => p.IsMatch).Id);
        Assert.Equal(2, r.Lines.Count);
        Assert.All(r.Lines, l => Assert.Equal(l.Quantity, l.TaggedCount));
        Assert.All(r.Pieces, p => Assert.NotNull(p.LineLabel));
        Assert.Contains(r.Timeline, e => e.Title == "Tag created");
        Assert.Contains(r.Timeline, e => e.Title == "Order created");
    }

    [Fact]
    public async Task Resolves_by_printed_code_in_any_case_and_without_dash()
    {
        var (o, tags) = await TaggedOrderAsync();
        var code = tags.Pieces[0].PieceCode; // G-XXXXXX

        foreach (var typed in new[] { code, code.ToLowerInvariant(), code.Replace("-", ""), "  " + code + " " })
        {
            var r = await Lookup().LookupAsync(typed);
            Assert.True(r.Found, typed + ": " + r.Message);
            Assert.Equal(o.OrderId, r.Order!.Id);
            Assert.Equal(code, r.Matched!.Code);
            Assert.True(r.Pieces.Single(p => p.PieceCode == code).IsMatch);
        }
    }

    [Fact]
    public async Task Voided_piece_still_resolves_its_order_and_shows_as_voided()
    {
        var (o, tags) = await TaggedOrderAsync();
        var p = tags.Pieces[0];
        var v = await new GarmentService(_pg.NewContext()).VoidAsync(p.Id, o.StaffId, new VoidPieceRequest("Torn label"));
        Assert.True(v.IsSuccess, v.Error);

        var r = await Lookup().LookupAsync(p.PieceCode);

        Assert.True(r.Found);
        Assert.Equal(o.OrderId, r.Order!.Id);
        var hit = r.Pieces.Single(x => x.IsMatch);
        Assert.True(hit.IsVoided);
        Assert.Equal("Torn label", hit.VoidReason);
        Assert.Contains("VOIDED", r.Message);
        Assert.Contains(r.Timeline, e => e.Title == "Tag voided" && e.PieceCode == p.PieceCode);
    }

    [Fact]
    public async Task Resolves_by_order_number_case_insensitive_and_by_order_id()
    {
        var (o, _) = await TaggedOrderAsync();

        var lower = await Lookup().LookupAsync(o.OrderNumber.ToLowerInvariant());
        Assert.True(lower.Found, lower.Message);
        Assert.Equal("order", lower.Matched!.Kind);
        Assert.Null(lower.Matched.PieceId);
        Assert.Equal(o.OrderId, lower.Order!.Id);
        Assert.DoesNotContain(lower.Pieces, p => p.IsMatch);
        Assert.Equal(3, lower.Pieces.Count);

        var hash = await Lookup().LookupAsync("#" + o.OrderNumber);
        Assert.Equal(o.OrderId, hash.Order!.Id);

        var byId = await Lookup().LookupAsync(o.OrderId.ToString());
        Assert.Equal(o.OrderId, byId.Order!.Id);

        var payload = await Lookup().LookupAsync($"pezvo:v1:order:{o.OrderId:N}");
        Assert.Equal(o.OrderId, payload.Order!.Id);
    }

    [Fact]
    public async Task PZV_order_number_resolves_without_its_prefix()
    {
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 1));
        var number = $"PZV-20991231-{Random.Shared.Next(1000, 9999)}{Random.Shared.Next(0, 9)}";
        await using (var db = _pg.NewContext())
        {
            var order = await db.Orders.SingleAsync(x => x.Id == o.OrderId);
            order.OrderNumber = number;
            await db.SaveChangesAsync();
        }

        var r = await Lookup().LookupAsync(number["PZV-".Length..]);

        Assert.True(r.Found, r.Message);
        Assert.Equal(o.OrderId, r.Order!.Id);
        Assert.Empty(r.Pieces); // untagged order still shows its lines
        Assert.Single(r.Lines);
    }

    [Theory]
    [InlineData("G-ZZZZZZ", "not_found")]
    [InlineData("PZV-19000101-0001", "not_found")]
    [InlineData("", "invalid")]
    [InlineData("https://evil.example/x?y", "invalid")]
    [InlineData("pezvo:v1:bag:abc", "unsupported")]
    public async Task Unknown_or_invalid_codes_say_so(string code, string outcome)
    {
        var r = await Lookup().LookupAsync(code);
        Assert.False(r.Found);
        Assert.Equal(outcome, r.Outcome);
        Assert.Null(r.Order);
        Assert.False(string.IsNullOrWhiteSpace(r.Message));
        if (outcome == "not_found") Assert.Equal(LookupService.NotFoundMessage, r.Message);
    }

    [Fact]
    public async Task Rider_sees_own_job_and_is_refused_others()
    {
        // Seeded PickedUp orders get a pickup assignment for a rider whose user is StaffId.
        var (mine, tags) = await TaggedOrderAsync();
        var other = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 1));

        var ok = await Lookup().LookupForRiderAsync(tags.Pieces[0].PieceCode, mine.StaffId);
        Assert.True(ok.Found, ok.Message);
        Assert.Equal(mine.OrderId, ok.Order!.Id);
        Assert.NotNull(ok.RiderAssignmentId);
        Assert.Equal("Test Staff", ok.Order.PickupRiderName);

        var refused = await Lookup().LookupForRiderAsync(other.OrderNumber, mine.StaffId);
        Assert.Equal("not_yours", refused.Outcome);
        Assert.Equal(LookupService.NotYoursMessage, refused.Message);
        Assert.Null(refused.Order);

        var stranger = await Lookup().LookupForRiderAsync(mine.OrderNumber, Guid.NewGuid());
        Assert.Equal("not_yours", stranger.Outcome);
    }

    [Fact]
    public async Task Shoe_photos_are_grouped_and_every_photo_is_signed()
    {
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 1));
        await using (var db = _pg.NewContext())
        {
            var order = await db.Orders.SingleAsync(x => x.Id == o.OrderId);
            order.PickupPhotoUrls = new()
            {
                $"https://x.blob/photos/pickup-photos/{o.OrderId}/a.jpg",
                $"https://x.blob/photos/shoe-photos/{o.OrderId}/pair1/1.jpg",
                $"https://x.blob/photos/shoe-photos/{o.OrderId}/pair1/2.jpg",
            };
            await db.SaveChangesAsync();
        }

        var r = LookupService.SignPhotos(await Lookup().LookupAsync(o.OrderNumber), u => u + "?sig=1");

        Assert.Single(r.PickupPhotoUrls);
        Assert.EndsWith("?sig=1", r.PickupPhotoUrls[0]);
        var shoe = Assert.Single(r.ShoeItems);
        Assert.Equal("pair1", shoe.Key);
        Assert.Equal(2, shoe.PhotoUrls.Count);
        Assert.All(shoe.PhotoUrls, u => Assert.EndsWith("?sig=1", u));
    }

    [Fact]
    public void Status_labels_read_plainly()
    {
        Assert.Equal("Washing", LookupService.StatusLabel(OrderStatus.InProcess, "Washing"));
        Assert.Equal("At shop", LookupService.StatusLabel(OrderStatus.InProcess, "AtFacility"));
        Assert.Equal("Out for delivery", LookupService.StatusLabel(OrderStatus.OutForDelivery, null));
    }
}
