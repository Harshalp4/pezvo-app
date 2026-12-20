namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Enums;

/// <summary>Route table: pure, no database.</summary>
public class ServiceRouteTests
{
    [Fact]
    public void IronOnly_skips_washing()
    {
        var steps = ServiceRoutes.StepsFor(ServiceRoute.IronOnly);
        Assert.DoesNotContain(PieceStage.Washing, steps);
        Assert.DoesNotContain(PieceStage.Drying, steps);
        Assert.Equal(new[] { PieceStage.Ironing }, ServiceRoutes.NextSteps(ServiceRoute.IronOnly, PieceStage.Received));
        Assert.False(ServiceRoutes.CanMoveForward(ServiceRoute.IronOnly, PieceStage.Received, PieceStage.Washing));
    }

    [Fact]
    public void WashFold_skips_ironing()
    {
        var steps = ServiceRoutes.StepsFor(ServiceRoute.WashFold);
        Assert.DoesNotContain(PieceStage.Ironing, steps);
        Assert.Equal(new[] { PieceStage.Folding }, ServiceRoutes.NextSteps(ServiceRoute.WashFold, PieceStage.Drying));
    }

    [Fact]
    public void Spotting_is_optional_and_QC_comes_before_packing()
    {
        Assert.Equal(new[] { PieceStage.Spotting, PieceStage.Washing },
            ServiceRoutes.NextSteps(ServiceRoute.WashIron, PieceStage.Sorted));
        foreach (var r in Enum.GetValues<ServiceRoute>())
        {
            var s = ServiceRoutes.StepsFor(r);
            Assert.Equal(PieceStage.Packed, s[^1]);
            Assert.Equal(PieceStage.QualityCheck, s[^2]);
            Assert.Empty(ServiceRoutes.NextSteps(r, PieceStage.Packed));
        }
    }

    [Theory]
    [InlineData("Wash + Iron", "clothes", ServiceRoute.WashIron)]
    [InlineData("Wash + Fold", "clothes", ServiceRoute.WashFold)]
    [InlineData("Steam Press", "clothes", ServiceRoute.IronOnly)]
    [InlineData("Iron Only", "clothes", ServiceRoute.IronOnly)]
    [InlineData("Dry Clean", "clothes", ServiceRoute.Specialist)]
    [InlineData("Home Linen", "home_linen", ServiceRoute.WashFold)]
    [InlineData("Shoe Cleaning", "specialty", ServiceRoute.Specialist)]
    [InlineData("Premium Hand Wash", "clothes", ServiceRoute.WashIron)]
    public void RouteFor_maps_catalogue_services(string name, string category, ServiceRoute expected) =>
        Assert.Equal(expected, ServiceRoutes.RouteFor(name, category));
}

/// <summary>Tag payload parsing: pure, no database.</summary>
public class PieceCodeTests
{
    [Fact]
    public void Payload_round_trips_and_carries_no_customer_data()
    {
        var id = Guid.NewGuid();
        var payload = PieceCodes.Payload(id);
        Assert.Matches("^pezvo:v1:piece:[0-9a-f]{32}$", payload);
        var t = PieceCodes.Parse(payload);
        Assert.Equal(ScanKind.Piece, t.Kind);
        Assert.Equal(id, t.PieceId);
    }

    [Theory]
    [InlineData("", ScanKind.Invalid)]
    [InlineData("pezvo:v1:piece:not-a-guid", ScanKind.Invalid)]
    [InlineData("pezvo:v1:piece", ScanKind.Invalid)]
    [InlineData("pezvo:v2:piece:00000000000000000000000000000000", ScanKind.Unsupported)]
    [InlineData("pezvo:v1:bag:abc", ScanKind.Unsupported)]
    [InlineData("pezvo:v1:spaceship:abc", ScanKind.Unsupported)]
    [InlineData("https://evil.example/x?y", ScanKind.Invalid)]
    [InlineData("g-7kq2m", ScanKind.Piece)]
    [InlineData("G-7KQ2MX", ScanKind.Piece)]   // new 6-char codes
    [InlineData("g7kq2mx", ScanKind.Piece)]
    [InlineData("PZV-20261206-0088", ScanKind.Order)]
    public void Parse_classifies_codes(string code, ScanKind kind) => Assert.Equal(kind, PieceCodes.Parse(code).Kind);

    [Fact]
    public void Piece_codes_use_unambiguous_alphabet()
    {
        for (var i = 0; i < 500; i++)
            Assert.Matches("^G-[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{6}$", PieceCodes.NewPieceCode());
    }

    [Fact]
    public void Old_five_char_and_new_six_char_codes_both_parse_to_their_code()
    {
        Assert.Equal("G-7KQ2M", PieceCodes.Parse("g-7kq2m").PieceCode);
        Assert.Equal("G-7KQ2MX", PieceCodes.Parse("G7KQ2MX").PieceCode);
        Assert.NotEqual(ScanKind.Piece, PieceCodes.Parse("G-7KQ2MXY").Kind); // 7 chars: not a tag
    }
}

[Collection("pg")]
public class GarmentServiceTests
{
    private readonly PostgresFixture _pg;
    public GarmentServiceTests(PostgresFixture pg) => _pg = pg;

    private GarmentService Svc(out Infrastructure.Data.AppDbContext db)
    {
        db = _pg.NewContext();
        return new GarmentService(db);
    }

    /// <summary>Order with 3 shirts (Wash + Iron), counts confirmed.</summary>
    private async Task<SeededOrder> ThreeShirtsCountedAsync()
    {
        await _pg.SetModeAsync("optional");
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 3));
        var svc = Svc(out var db);
        var lineId = (await db.OrderItems.SingleAsync(i => i.OrderId == o.OrderId)).Id;
        var r = await svc.RecordCountAsync(o.OrderId, o.StaffId, new CountCheckRequest(new() { new(lineId, 3) }, null));
        Assert.True(r.IsSuccess, r.Error);
        return o;
    }

    private async Task<GarmentOrderDto> GenerateAsync(SeededOrder o)
    {
        var r = await Svc(out _).GenerateAsync(o.OrderId, o.StaffId);
        Assert.True(r.IsSuccess, r.Error);
        return r.Value!;
    }

    private async Task PrintAndVerifyAllAsync(SeededOrder o, GarmentOrderDto dto)
    {
        var ids = dto.Pieces.Where(p => !p.IsVoided).Select(p => p.Id).ToList();
        Assert.True((await Svc(out _).RecordPrintAsync(o.StaffId, new(ids, "submitted", "pdf-preview", null, null), null)).IsSuccess);
        foreach (var p in dto.Pieces.Where(p => !p.IsVoided))
        {
            var v = await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(p.Payload, null), null);
            Assert.Equal("verified", v.Value!.Outcome);
        }
    }

    // 1
    [Fact]
    public async Task Quantity_three_creates_exactly_three_distinct_pieces()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        Assert.True(dto.Enrolled);
        Assert.Equal(3, dto.Pieces.Count);
        Assert.Equal(3, dto.Pieces.Select(p => p.Id).Distinct().Count());
        Assert.Equal(3, dto.Pieces.Select(p => p.PieceCode).Distinct().Count());
        Assert.Equal(new[] { 1, 2, 3 }, dto.Pieces.Select(p => p.Seq).OrderBy(s => s));
        Assert.All(dto.Pieces, p => Assert.Equal("WashIron", p.Route));
        Assert.All(dto.Pieces, p => Assert.DoesNotContain(p.OrderNumber, p.Payload));
        await using var db = _pg.NewContext();
        Assert.Equal(3, await db.PieceEvents.CountAsync(e => e.OrderId == o.OrderId && e.Type == "Created"));
    }

    // 2
    [Fact]
    public async Task Retrying_generation_creates_no_duplicates()
    {
        var o = await ThreeShirtsCountedAsync();
        await GenerateAsync(o);
        var again = await GenerateAsync(o);
        Assert.Equal(3, again.Pieces.Count);
        await using var db = _pg.NewContext();
        Assert.Equal(3, await db.GarmentPieces.CountAsync(p => p.OrderId == o.OrderId));
        Assert.Equal(3, await db.PieceEvents.CountAsync(e => e.OrderId == o.OrderId && e.Type == "Created"));
    }

    // Code clashes: a generator that keeps returning a taken code must make
    // GenerateAsync fail clearly, not report success with no tags.
    [Fact]
    public async Task Generate_fails_clearly_when_codes_keep_clashing()
    {
        var first = await ThreeShirtsCountedAsync();
        var taken = (await GenerateAsync(first)).Pieces.First().PieceCode;

        var o = await ThreeShirtsCountedAsync();
        await using var db = _pg.NewContext();
        var r = await new GarmentService(db) { CodeGenerator = () => taken }.GenerateAsync(o.OrderId, o.StaffId);
        Assert.False(r.IsSuccess);
        Assert.Equal(409, r.StatusCode);
        Assert.Contains("unique tag codes", r.Error);
        await using var check = _pg.NewContext();
        Assert.Equal(0, await check.GarmentPieces.CountAsync(p => p.OrderId == o.OrderId));
        Assert.False((await check.Orders.SingleAsync(x => x.Id == o.OrderId)).GarmentTrackingEnabled);
    }

    [Fact]
    public async Task Generate_recovers_from_a_few_clashes_and_duplicates_in_the_batch()
    {
        var first = await ThreeShirtsCountedAsync();
        var taken = (await GenerateAsync(first)).Pieces.First().PieceCode;

        var o = await ThreeShirtsCountedAsync();
        // Taken code twice, then the same fresh code for the whole batch, then real codes.
        var queue = new Queue<string>(new[] { taken, taken, "G-SAME22", "G-SAME22", "G-SAME22" });
        await using var db = _pg.NewContext();
        var svc = new GarmentService(db)
        {
            CodeGenerator = () => queue.Count > 0 ? queue.Dequeue() : PieceCodes.NewPieceCode(),
        };
        var r = await svc.GenerateAsync(o.OrderId, o.StaffId);
        Assert.True(r.IsSuccess, r.Error);
        var codes = r.Value!.Pieces.Select(p => p.PieceCode).ToList();
        Assert.Equal(3, codes.Count);
        Assert.Equal(3, codes.Distinct().Count());
        Assert.DoesNotContain(taken, codes);
    }

    // 15 (generation side): two devices tap Generate at the same instant.
    [Fact]
    public async Task Concurrent_generation_cannot_double_create()
    {
        var o = await ThreeShirtsCountedAsync();
        var results = await Task.WhenAll(Enumerable.Range(0, 4).Select(_ => Task.Run(async () =>
        {
            await using var db = _pg.NewContext();
            return await new GarmentService(db).GenerateAsync(o.OrderId, o.StaffId);
        })));
        Assert.All(results, r => Assert.True(r.IsSuccess, r.Error));
        await using var check = _pg.NewContext();
        Assert.Equal(3, await check.GarmentPieces.CountAsync(p => p.OrderId == o.OrderId));
    }

    // 3
    [Fact]
    public async Task Reprint_keeps_same_piece_needs_reason_and_needs_rescan()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        await PrintAndVerifyAllAsync(o, dto);
        var piece = dto.Pieces[0];

        var noReason = await Svc(out _).RecordPrintAsync(o.StaffId, new(new() { piece.Id }, "submitted", "pdf-preview", null, null), null);
        Assert.False(noReason.IsSuccess);

        var r = await Svc(out _).RecordPrintAsync(o.StaffId, new(new() { piece.Id }, "submitted", "pdf-preview", "Label smudged", null), null);
        Assert.True(r.IsSuccess, r.Error);
        var after = r.Value!.Single();
        Assert.Equal(piece.Id, after.Id);
        Assert.Equal(piece.PieceCode, after.PieceCode);
        Assert.Equal(piece.Payload, after.Payload);
        Assert.Equal("Printed", after.TagStatus); // must be scanned again once attached
        Assert.Equal(2, after.PrintCount);
        await using var db = _pg.NewContext();
        Assert.Equal(3, await db.GarmentPieces.CountAsync(p => p.OrderId == o.OrderId));
        var ev = await db.PieceEvents.SingleAsync(e => e.PieceId == piece.Id && e.Type == "TagReprinted");
        Assert.Equal("Label smudged", ev.Reason);
    }

    [Fact]
    public async Task Failed_print_is_recorded_without_changing_tag_state()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var r = await Svc(out _).RecordPrintAsync(o.StaffId, new(new() { dto.Pieces[0].Id }, "failed", "pdf-preview", null, "Printer offline"), null);
        Assert.True(r.IsSuccess);
        Assert.Equal("NotPrinted", r.Value!.Single().TagStatus);
        Assert.Equal(0, r.Value!.Single().PrintCount);
    }

    // 4
    [Fact]
    public async Task Unknown_and_malformed_scans_are_explained()
    {
        var svc = Svc(out _);
        Assert.Equal("invalid", (await svc.ScanAsync("hello world!")).Value!.Kind);
        Assert.Equal("invalid", (await svc.ScanAsync("pezvo:v1:piece:zzz")).Value!.Kind);
        Assert.Equal("unsupported", (await svc.ScanAsync("pezvo:v9:piece:abc")).Value!.Kind);
        Assert.Equal("not_found", (await svc.ScanAsync(PieceCodes.Payload(Guid.NewGuid()))).Value!.Kind);
        Assert.Equal("not_found", (await svc.ScanAsync("PZV-NOPE-0000")).Value!.Kind);

        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var byPayload = (await svc.ScanAsync(dto.Pieces[1].Payload)).Value!;
        Assert.Equal("piece", byPayload.Kind);
        Assert.Equal(dto.Pieces[1].Id, byPayload.Piece!.Id);
        var byCode = (await svc.ScanAsync(dto.Pieces[1].PieceCode.ToLowerInvariant())).Value!;
        Assert.Equal(dto.Pieces[1].Id, byCode.Piece!.Id);
        Assert.Equal("order", (await svc.ScanAsync(o.OrderNumber)).Value!.Kind);
        // A scan only identifies: it changes nothing.
        Assert.Equal("Registered", byPayload.Piece.Stage);
    }

    // 5
    [Fact]
    public async Task Duplicate_verify_scans_record_one_event()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var p = dto.Pieces[0];
        var first = await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(p.Payload, null), null);
        var second = await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(p.Payload, null), null);
        Assert.Equal("verified", first.Value!.Outcome);
        Assert.Equal("already", second.Value!.Outcome);
        Assert.Equal(1, second.Value!.Order!.Summary.Verified);
        await using var db = _pg.NewContext();
        Assert.Equal(1, await db.PieceEvents.CountAsync(e => e.PieceId == p.Id && e.Type == "TagVerified"));
    }

    // 6 (intake side): a tag from another order never verifies here.
    [Fact]
    public async Task Tag_from_another_order_is_rejected()
    {
        var a = await ThreeShirtsCountedAsync();
        var b = await ThreeShirtsCountedAsync();
        var aDto = await GenerateAsync(a);
        await GenerateAsync(b);
        var r = await Svc(out _).VerifyTagAsync(b.OrderId, b.StaffId, new(aDto.Pieces[0].Payload, null), null);
        Assert.Equal("wrong_order", r.Value!.Outcome);
        Assert.Contains(a.OrderNumber, r.Value.Message);
        await using var db = _pg.NewContext();
        Assert.Equal(TagStatus.NotPrinted, (await db.GarmentPieces.FindAsync(aDto.Pieces[0].Id))!.TagStatus);
    }

    // 19
    [Fact]
    public async Task Network_retries_with_same_key_do_not_duplicate_events()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var ids = dto.Pieces.Select(p => p.Id).ToList();
        for (var i = 0; i < 3; i++)
            Assert.True((await Svc(out _).RecordPrintAsync(o.StaffId, new(ids, "submitted", "pdf-preview", null, null), "print-123")).IsSuccess);
        var v1 = await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[0].Payload, null), "verify-abc");
        var v2 = await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[0].Payload, null), "verify-abc");
        Assert.Equal("verified", v1.Value!.Outcome);
        Assert.Equal("already", v2.Value!.Outcome);
        await using var db = _pg.NewContext();
        Assert.Equal(3, await db.PieceEvents.CountAsync(e => e.OrderId == o.OrderId && e.Type == "TagPrinted"));
        Assert.All(await db.GarmentPieces.Where(p => p.OrderId == o.OrderId).ToListAsync(), p => Assert.Equal(1, p.PrintCount));
    }

    [Fact]
    public async Task Release_needs_every_tag_scanned_then_completes_intake()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        await Svc(out _).RecordPrintAsync(o.StaffId, new(dto.Pieces.Select(p => p.Id).ToList(), "submitted", "pdf-preview", null, null), null);
        await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[0].Payload, null), null);
        await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[1].Payload, null), null);

        var blocked = await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId);
        Assert.False(blocked.IsSuccess);
        Assert.Contains("not scanned", blocked.Error);

        await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[2].Payload, null), null);
        var ok = await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId);
        Assert.True(ok.IsSuccess, ok.Error);
        Assert.True(ok.Value.OrderMovedToFacility);
        await using var db = _pg.NewContext();
        var order = await db.Orders.FindAsync(o.OrderId);
        Assert.Equal(OrderStatus.InProcess, order!.Status);
        Assert.Equal("AtFacility", order.FacilityStage);
        Assert.All(await db.GarmentPieces.Where(p => p.OrderId == o.OrderId).ToListAsync(),
            p => Assert.Equal(PieceStage.Received, p.Stage));
        Assert.Equal(3, await db.PieceEvents.CountAsync(e => e.OrderId == o.OrderId && e.Type == "Released"));
    }

    // 18: the legacy paths ask these gates; they must refuse enrolled orders
    // that haven't passed the garment rules.
    [Fact]
    public async Task Legacy_paths_cannot_bypass_garment_gates()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var svc = Svc(out var db);
        var order = await db.Orders.SingleAsync(x => x.Id == o.OrderId);

        Assert.NotNull(await svc.IntakeBlockAsync(order));     // accept-intake / admin → InProcess
        Assert.NotNull(await svc.ReadyBlockAsync(order));      // Ready / dispatch / OFD / admin
        Assert.NotNull(await svc.ItemsEditBlockAsync(order.Id)); // item editor can't orphan tags

        await PrintAndVerifyAllAsync(o, dto);
        Assert.True((await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId)).IsSuccess);
        await using var db2 = _pg.NewContext();
        var released = await db2.Orders.SingleAsync(x => x.Id == o.OrderId);
        var svc2 = new GarmentService(db2);
        Assert.Null(await svc2.ProcessingBlockAsync(released));
        // Until QC/packing ship, an enrolled order passes Ready only with all
        // tags verified, released and nothing on hold.
        Assert.Null(await svc2.ReadyBlockAsync(released));

        var p = await db2.GarmentPieces.FirstAsync(x => x.OrderId == o.OrderId);
        p.IsOnHold = true;
        await db2.SaveChangesAsync();
        Assert.Contains("on hold", await svc2.ReadyBlockAsync(released));
    }

    // 17 / 20: orders outside the pilot are untouched.
    [Fact]
    public async Task Non_enrolled_and_historical_orders_are_unaffected()
    {
        await _pg.SetModeAsync("optional");
        var legacy = await _pg.SeedOrderAsync(OrderStatus.InProcess, ("Wash + Iron", "clothes", "Shirt", 2));
        var delivered = await _pg.SeedOrderAsync(OrderStatus.Delivered, ("Dry Clean", "clothes", "Saree", 1));
        var svc = Svc(out var db);
        var lo = await db.Orders.SingleAsync(x => x.Id == legacy.OrderId);
        Assert.Null(await svc.ReadyBlockAsync(lo));
        Assert.Null(await svc.ProcessingBlockAsync(lo));
        Assert.Null(await svc.IntakeBlockAsync(lo));

        var d = await svc.GenerateAsync(delivered.OrderId, delivered.StaffId);
        Assert.False(d.IsSuccess);
        await using var check = _pg.NewContext();
        Assert.False((await check.Orders.FindAsync(delivered.OrderId))!.GarmentTrackingEnabled);
        Assert.Equal(0, await check.GarmentPieces.CountAsync(p => p.OrderId == delivered.OrderId));
    }

    [Fact]
    public async Task Switched_off_means_no_enrolment_but_existing_tags_keep_their_gates()
    {
        var o = await ThreeShirtsCountedAsync();
        await GenerateAsync(o);
        await _pg.SetModeAsync("off");
        try
        {
            var fresh = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 1));
            var r = await Svc(out _).GenerateAsync(fresh.OrderId, fresh.StaffId);
            Assert.False(r.IsSuccess);
            Assert.Contains("switched off", r.Error);

            var svc = Svc(out var db);
            var enrolled = await db.Orders.SingleAsync(x => x.Id == o.OrderId);
            Assert.NotNull(await svc.ReadyBlockAsync(enrolled)); // still gated
            Assert.Equal(3, (await svc.GetOrderAsync(o.OrderId)).Value!.Pieces.Count); // history kept
        }
        finally { await _pg.SetModeAsync("optional"); }
    }

    [Fact]
    public async Task Required_mode_blocks_untagged_intake()
    {
        await _pg.SetModeAsync("required");
        try
        {
            var o = await _pg.SeedOrderAsync(lines: ("Steam Press", "clothes", "Shirt", 2));
            var svc = Svc(out var db);
            var order = await db.Orders.SingleAsync(x => x.Id == o.OrderId);
            Assert.Contains("required", await svc.IntakeBlockAsync(order));
        }
        finally { await _pg.SetModeAsync("optional"); }
    }

    [Fact]
    public async Task Count_difference_blocks_generation_until_resolved()
    {
        await _pg.SetModeAsync("optional");
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 3));
        var svc = Svc(out var db);
        var lineId = (await db.OrderItems.SingleAsync(i => i.OrderId == o.OrderId)).Id;

        var counted = await svc.RecordCountAsync(o.OrderId, o.StaffId, new(new() { new(lineId, 2) }, "One shirt missing"));
        Assert.Single(counted.Value!.Discrepancies);
        // Recording the same difference twice doesn't duplicate it.
        await Svc(out _).RecordCountAsync(o.OrderId, o.StaffId, new(new() { new(lineId, 2) }, null));
        Assert.False((await Svc(out _).GenerateAsync(o.OrderId, o.StaffId)).IsSuccess);

        // Bill untouched: still quantity 3.
        await using (var check = _pg.NewContext())
            Assert.Equal(3, (await check.OrderItems.FindAsync(lineId))!.Quantity);

        var d = counted.Value!.Discrepancies[0];
        Assert.False((await Svc(out _).ResolveDiscrepancyAsync(d.Id, o.StaffId, new("other", ""))).IsSuccess);
        Assert.True((await Svc(out _).ResolveDiscrepancyAsync(d.Id, o.StaffId, new("other", "Found it in the bag lining"))).IsSuccess);
        Assert.True((await Svc(out _).GenerateAsync(o.OrderId, o.StaffId)).IsSuccess);
    }

    [Fact]
    public async Task Void_before_release_keeps_history_and_regenerate_fills_the_gap()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        var victim = dto.Pieces[2];
        Assert.False((await Svc(out _).VoidAsync(victim.Id, o.StaffId, new(""))).IsSuccess);
        Assert.True((await Svc(out _).VoidAsync(victim.Id, o.StaffId, new("Tag torn while attaching"))).IsSuccess);

        var again = await GenerateAsync(o);
        Assert.Equal(4, again.Pieces.Count);
        Assert.Equal(3, again.Pieces.Count(p => !p.IsVoided));
        Assert.Equal(4, again.Pieces.Max(p => p.Seq)); // new identity, old one kept
        await using var db = _pg.NewContext();
        Assert.True(await db.PieceEvents.AnyAsync(e => e.PieceId == victim.Id && e.Type == "Voided"));
    }

    [Fact]
    public async Task Released_pieces_cannot_be_voided()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        await PrintAndVerifyAllAsync(o, dto);
        await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId);
        Assert.False((await Svc(out _).VoidAsync(dto.Pieces[0].Id, o.StaffId, new("oops"))).IsSuccess);
    }

    [Fact]
    public async Task Set_parts_get_own_tags_and_must_be_verified()
    {
        await _pg.SetModeAsync("optional");
        var o = await _pg.SeedOrderAsync(lines: ("Dry Clean", "clothes", "Suit 2pc", 1));
        var svc = Svc(out var db);
        var lineId = (await db.OrderItems.SingleAsync(i => i.OrderId == o.OrderId)).Id;
        await svc.RecordCountAsync(o.OrderId, o.StaffId, new(new() { new(lineId, 1) }, null));
        var dto = await GenerateAsync(o);
        var part = await Svc(out _).AddComponentAsync(dto.Pieces[0].Id, o.StaffId, new("Trousers"));
        Assert.True(part.IsSuccess, part.Error);
        Assert.Equal(dto.Pieces[0].Id, part.Value!.ParentPieceId);
        Assert.Equal("Specialist", part.Value.Route);

        var all = (await Svc(out _).GetOrderAsync(o.OrderId)).Value!;
        Assert.Equal(2, all.Pieces.Count);
        Assert.Equal(1, all.Lines.Single().ActivePieces); // parts don't count against quantity
        Assert.True((await Svc(out _).GenerateAsync(o.OrderId, o.StaffId)).Value!.Pieces.Count == 2); // no extra main piece

        await Svc(out _).RecordPrintAsync(o.StaffId, new(all.Pieces.Select(p => p.Id).ToList(), "submitted", "pdf-preview", null, null), null);
        await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(dto.Pieces[0].Payload, null), null);
        Assert.False((await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId)).IsSuccess); // trousers not scanned
        await Svc(out _).VerifyTagAsync(o.OrderId, o.StaffId, new(part.Value.PieceCode, null), null);
        Assert.True((await Svc(out _).ReleaseAsync(o.OrderId, o.StaffId)).IsSuccess);
    }

    [Fact]
    public async Task Piece_history_answers_who_and_when()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        await Svc(out _).UpdateDetailsAsync(dto.Pieces[0].Id, o.StaffId, new(null, "Blue", "Cold wash", "Small stain on cuff"));
        var detail = (await Svc(out _).GetPieceAsync(dto.Pieces[0].Id)).Value!;
        Assert.Equal("Blue", detail.Piece.Colour);
        Assert.Equal("Test Staff", detail.Piece.LastActorName);
        Assert.Equal(new[] { "DetailsUpdated", "Created" }, detail.Events.Select(e => e.Type));
        Assert.All(detail.Events, e => Assert.Equal("Test Staff", e.ActorName));
    }

    // ── Outbound checks ─────────────────────────────────────────────────────

    private async Task<(SeededOrder O, GarmentOrderDto Dto)> TaggedOrderAsync()
    {
        var o = await ThreeShirtsCountedAsync();
        var dto = await GenerateAsync(o);
        await PrintAndVerifyAllAsync(o, dto);
        return (o, dto);
    }

    [Fact]
    public async Task Ready_is_blocked_until_every_garment_is_pack_scanned()
    {
        var (o, dto) = await TaggedOrderAsync();
        await using (var db = _pg.NewContext())
        {
            var order = await db.Orders.FindAsync(o.OrderId);
            Assert.Contains("3 not scanned", await Svc(out _).PackBlockAsync(order!));
        }
        foreach (var p in dto.Pieces)
        {
            var r = await Svc(out _).CheckScanAsync(o.OrderId, o.StaffId, p.PieceCode, handover: false);
            Assert.Equal("ok", r.Value!.Outcome);
        }
        await using var db2 = _pg.NewContext();
        Assert.Null(await Svc(out _).PackBlockAsync((await db2.Orders.FindAsync(o.OrderId))!));
        var list = await Svc(out _).GetCheckListAsync(o.OrderId, handover: false);
        Assert.Equal(3, list!.Done);
        Assert.Equal(3, list.Total);
        Assert.Equal(1, await db2.PieceEvents.CountAsync(e => e.PieceId == dto.Pieces[0].Id && e.Type == "PackScanned"));
    }

    [Fact]
    public async Task Pack_scan_rejects_other_orders_and_repeats()
    {
        var (a, aDto) = await TaggedOrderAsync();
        var (b, _) = await TaggedOrderAsync();
        var wrong = await Svc(out _).CheckScanAsync(b.OrderId, b.StaffId, aDto.Pieces[0].Payload, handover: false);
        Assert.Equal("wrong_order", wrong.Value!.Outcome);
        Assert.Contains(a.OrderNumber, wrong.Value.Message);
        Assert.Equal(0, wrong.Value.Done);

        Assert.Equal("ok", (await Svc(out _).CheckScanAsync(a.OrderId, a.StaffId, aDto.Pieces[0].PieceCode, false)).Value!.Outcome);
        var again = await Svc(out _).CheckScanAsync(a.OrderId, a.StaffId, aDto.Pieces[0].PieceCode, false);
        Assert.Equal("already", again.Value!.Outcome);
        Assert.Equal(1, again.Value.Done);
        Assert.Equal("not_a_tag", (await Svc(out _).CheckScanAsync(a.OrderId, a.StaffId, a.OrderNumber, false)).Value!.Outcome);
    }

    [Fact]
    public async Task Handover_check_only_blocks_delivery_when_required()
    {
        var (o, dto) = await TaggedOrderAsync();
        await using var db = _pg.NewContext();
        var order = (await db.Orders.FindAsync(o.OrderId))!;

        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "optional");
        Assert.Null(await Svc(out _).HandoverBlockAsync(order));

        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "required");
        Assert.Contains("3 not scanned", await Svc(out _).HandoverBlockAsync(order));
        foreach (var p in dto.Pieces)
            Assert.Equal("ok", (await Svc(out _).CheckScanAsync(o.OrderId, o.StaffId, p.Payload, handover: true)).Value!.Outcome);
        Assert.Null(await Svc(out _).HandoverBlockAsync(order));

        // Handover scans don't count as pack scans.
        Assert.Equal(0, (await Svc(out _).GetCheckListAsync(o.OrderId, handover: false))!.Done);
        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "optional");
    }

    [Fact]
    public async Task Untagged_orders_are_never_blocked_by_outbound_checks()
    {
        await _pg.SetModeAsync("optional");
        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "required");
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 2));
        await using var db = _pg.NewContext();
        var order = (await db.Orders.FindAsync(o.OrderId))!;
        Assert.Null(await Svc(out _).PackBlockAsync(order));
        Assert.Null(await Svc(out _).HandoverBlockAsync(order));
        Assert.False((await Svc(out _).GetCheckListAsync(o.OrderId, handover: true))!.Tagged);
        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "optional");
    }
}
