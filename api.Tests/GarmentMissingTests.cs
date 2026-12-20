namespace Pezvo.API.Tests;

using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Application.DTOs.Notification;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Services.Garments;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.BackgroundServices;

/// <summary>Remembers staff alerts (missing garment, pickup nobody accepted).</summary>
public class StaffAlerts : INotificationService
{
    public List<(Guid OrderId, string OrderNumber, string Type, string Title, string Body)> Alerts { get; } = new();

    public Task NotifyStaffAlertAsync(Guid orderId, string orderNumber, string type, string title, string body)
    {
        Alerts.Add((orderId, orderNumber, type, title, body));
        return Task.CompletedTask;
    }

    public Task SendNotificationAsync(Guid userId, string title, string body, NotificationType type, Guid? orderId = null) => Task.CompletedTask;
    public Task<Result<PaginatedResponse<NotificationDto>>> GetNotificationsAsync(Guid userId, int page, int pageSize) => throw new NotImplementedException();
    public Task<Result<bool>> MarkAsReadAsync(Guid userId, Guid notificationId) => throw new NotImplementedException();
    public Task<Result<bool>> MarkAllAsReadAsync(Guid userId) => throw new NotImplementedException();
    public Task<Result<bool>> DeleteAsync(Guid userId, Guid notificationId) => throw new NotImplementedException();
    public Task<Result<bool>> DeleteAllAsync(Guid userId) => throw new NotImplementedException();
    public Task<int> BroadcastAsync(string title, string body) => Task.FromResult(0);
    public Task NotifyRidersOfNewJobAsync(Guid orderId, string orderNumber, bool isUrgent, string? area, string? address = null, int itemCount = 0, string careKind = "regular") => Task.CompletedTask;
    public Task<TestAlertResult> SendTestJobAlertAsync(Guid userId) => Task.FromResult(new TestAlertResult(0, 0, new List<string>(), ""));
    public Task NotifyPickupReminderAsync(Guid orderId, string orderNumber, string? area, string title, string body, bool siren, Guid? assignedUserId) => Task.CompletedTask;
    public Task NotifyPickupEscalationAsync(Guid orderId, string orderNumber, string? area) => Task.CompletedTask;
    public Task<List<BroadcastHistoryDto>> GetBroadcastHistoryAsync() => Task.FromResult(new List<BroadcastHistoryDto>());
    public Task<Result<bool>> DeleteBroadcastAsync(DateTime sentAt, string title) => Task.FromResult(Result<bool>.Success(true));
}

[Collection("pg")]
public class GarmentMissingTests
{
    private readonly PostgresFixture _pg;
    public GarmentMissingTests(PostgresFixture pg) => _pg = pg;

    private GarmentService Svc(StaffAlerts? alerts = null) => new(_pg.NewContext(), alerts);

    /// <summary>3 shirts, tagged, verified and released into processing.</summary>
    private async Task<(SeededOrder O, List<PieceDto> Pieces)> ReleasedOrderAsync()
    {
        await _pg.SetModeAsync("optional");
        var o = await _pg.SeedOrderAsync(lines: ("Wash + Iron", "clothes", "Shirt", 3));
        await using (var db = _pg.NewContext())
        {
            var lineId = (await db.OrderItems.SingleAsync(i => i.OrderId == o.OrderId)).Id;
            Assert.True((await new GarmentService(db).RecordCountAsync(o.OrderId, o.StaffId,
                new CountCheckRequest(new() { new(lineId, 3) }, null))).IsSuccess);
        }
        var dto = (await Svc().GenerateAsync(o.OrderId, o.StaffId)).Value!;
        var ids = dto.Pieces.Select(p => p.Id).ToList();
        Assert.True((await Svc().RecordPrintAsync(o.StaffId, new(ids, "submitted", "pdf-preview", null, null), null)).IsSuccess);
        foreach (var p in dto.Pieces)
            Assert.Equal("verified", (await Svc().VerifyTagAsync(o.OrderId, o.StaffId, new(p.Payload, null), null)).Value!.Outcome);
        Assert.True((await Svc().ReleaseAsync(o.OrderId, o.StaffId)).IsSuccess);
        return (o, dto.Pieces);
    }

    private async Task<Order> OrderAsync(Guid id)
    {
        await using var db = _pg.NewContext();
        return (await db.Orders.AsNoTracking().FirstAsync(o => o.Id == id));
    }

    private async Task<Guid> AdminAsync()
    {
        await using var db = _pg.NewContext();
        var id = Guid.NewGuid();
        db.Users.Add(new User
        {
            Id = id, FirebaseUid = "admin-" + id.ToString("N"), Phone = "+91" + Random.Shared.NextInt64(6000000000, 9999999999),
            Name = "Owner", ReferralCode = id.ToString("N")[..8].ToUpperInvariant(), Role = UserRole.Admin,
        });
        await db.SaveChangesAsync();
        return id;
    }

    [Fact]
    public async Task Marking_missing_unblocks_Ready_and_alerts_staff()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        foreach (var p in pieces.Take(2))
            Assert.Equal("ok", (await Svc().CheckScanAsync(o.OrderId, o.StaffId, p.PieceCode, false)).Value!.Outcome);
        Assert.Contains("1 not scanned", await Svc().PackBlockAsync(await OrderAsync(o.OrderId)));

        var alerts = new StaffAlerts();
        var r = await Svc(alerts).MarkMissingAsync(pieces[2].Id, o.StaffId, new("cant_find", "Not on the rail"));
        Assert.True(r.IsSuccess, r.Error);
        Assert.True(r.Value!.IsMissing);
        Assert.Equal("Can't find", r.Value.MissingReasonLabel);

        var order = await OrderAsync(o.OrderId);
        Assert.Null(await Svc().PackBlockAsync(order));
        Assert.Null(await Svc().ReadyBlockAsync(order));

        var list = (await Svc().GetCheckListAsync(o.OrderId, handover: false))!;
        Assert.Equal(2, list.Done);
        Assert.Equal(2, list.Total);
        Assert.Equal(1, list.Missing);

        var alert = Assert.Single(alerts.Alerts);
        Assert.Equal("garment_missing", alert.Type);
        Assert.Contains(o.OrderNumber, alert.Title);
        Assert.Contains("Shirt", alert.Body);

        var summary = (await Svc().GetOrderAsync(o.OrderId)).Value!.Summary;
        Assert.Equal(1, summary.Missing);
        await using var db = _pg.NewContext();
        Assert.Equal(1, await db.PieceEvents.CountAsync(e => e.PieceId == pieces[2].Id && e.Type == "MarkedMissing"));
        Assert.Contains(await Svc().GetMissingItemsAsync(), m => m.PieceId == pieces[2].Id && m.State == "missing");
    }

    [Fact]
    public async Task Missing_needs_a_known_reason()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        Assert.False((await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new("lost it", null))).IsSuccess);
        Assert.False((await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new(null, null))).IsSuccess);
    }

    [Fact]
    public async Task Scanning_a_missing_tag_restores_it_and_packs_it()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new("cant_find", null));

        var r = await Svc().CheckScanAsync(o.OrderId, o.StaffId, pieces[0].Payload, handover: false);
        Assert.Equal("found", r.Value!.Outcome);
        Assert.Equal(0, r.Value.Missing);
        Assert.Equal(1, r.Value.Done);
        Assert.Equal(3, r.Value.Total);

        var piece = (await Svc().GetPieceAsync(pieces[0].Id)).Value!.Piece;
        Assert.False(piece.IsMissing);
        Assert.NotNull(piece.FoundAt);
        Assert.NotNull(piece.PackedAt);
    }

    [Fact]
    public async Task Scanning_a_missing_tag_in_another_order_says_where_it_belongs()
    {
        var (a, aPieces) = await ReleasedOrderAsync();
        var (b, _) = await ReleasedOrderAsync();
        await Svc().MarkMissingAsync(aPieces[1].Id, a.StaffId, new("other", "?"));
        var r = await Svc().CheckScanAsync(b.OrderId, b.StaffId, aPieces[1].PieceCode, false);
        Assert.Equal("found_other_order", r.Value!.Outcome);
        Assert.Contains(a.OrderNumber, r.Value.Message);
        Assert.False((await Svc().GetPieceAsync(aPieces[1].Id)).Value!.Piece.IsMissing);
    }

    [Fact]
    public async Task Lookup_scan_of_a_missing_tag_marks_it_found()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new("cant_find", null));
        await using var db = _pg.NewContext();
        var r = await new LookupService(db, new GarmentService(db)).LookupAsync(pieces[0].PieceCode, o.StaffId);
        Assert.True(r.Recovered);
        Assert.StartsWith("Found — this belongs to " + o.OrderNumber, r.RecoveredMessage);
        Assert.Equal(0, r.Order!.MissingCount);
    }

    [Fact]
    public async Task Found_after_delivery_is_flagged_to_return()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new("cant_find", null));
        await using (var db = _pg.NewContext())
        {
            var order = await db.Orders.FirstAsync(x => x.Id == o.OrderId);
            order.Status = OrderStatus.Delivered;
            await db.SaveChangesAsync();
        }
        var r = await Svc().MarkFoundAsync(pieces[0].Id, o.StaffId, null);
        Assert.True(r.Value!.Delivered);
        Assert.Contains("return trip", r.Value.Message);
        Assert.True(r.Value.Piece.ReturnPending);
        Assert.Contains(await Svc().GetMissingItemsAsync(), m => m.PieceId == pieces[0].Id && m.State == "return_pending");
        Assert.False((await Svc().MarkReturnedAsync(pieces[0].Id, o.StaffId)).Value!.ReturnPending);
    }

    [Fact]
    public async Task Only_an_admin_can_confirm_lost()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        await Svc().MarkMissingAsync(pieces[0].Id, o.StaffId, new("damaged", "Torn in machine"));

        var staff = await Svc().ConfirmLostAsync(pieces[0].Id, o.StaffId, "Refunded ₹200 to wallet");
        Assert.False(staff.IsSuccess);
        Assert.Equal(403, staff.StatusCode);

        var admin = await AdminAsync();
        Assert.False((await Svc().ConfirmLostAsync(pieces[0].Id, admin, " ")).IsSuccess); // note required
        var ok = await Svc().ConfirmLostAsync(pieces[0].Id, admin, "Refunded ₹200 to wallet");
        Assert.True(ok.IsSuccess, ok.Error);
        Assert.True(ok.Value!.IsLost);
        Assert.False(ok.Value.IsMissing);
        Assert.Equal("Refunded ₹200 to wallet", ok.Value.LostResolution);
        // Closed: no longer in the open list, still held back from the bag.
        Assert.DoesNotContain(await Svc().GetMissingItemsAsync(), m => m.PieceId == pieces[0].Id);
        Assert.Equal(1, (await Svc().GetCheckListAsync(o.OrderId, false))!.Missing);
    }

    [Fact]
    public async Task Manual_pack_counts_as_packed_and_is_flagged()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        Assert.False((await Svc().ManualCheckAsync(o.OrderId, pieces[0].Id, o.StaffId, "  ", false)).IsSuccess);

        var r = await Svc().ManualCheckAsync(o.OrderId, pieces[0].Id, o.StaffId, "Tag unreadable", false);
        Assert.Equal("manual_ok", r.Value!.Outcome);
        Assert.Equal(1, r.Value.Done);
        Assert.True(r.Value.Pieces.Single(p => p.Id == pieces[0].Id).Manual);
        foreach (var p in pieces.Skip(1))
            await Svc().CheckScanAsync(o.OrderId, o.StaffId, p.PieceCode, false);
        Assert.Null(await Svc().PackBlockAsync(await OrderAsync(o.OrderId)));

        var piece = (await Svc().GetPieceAsync(pieces[0].Id)).Value!.Piece;
        Assert.True(piece.PackedManually);
        Assert.Equal("Tag unreadable", piece.PackedManualReason);
        Assert.Equal("Test Staff", piece.PackedByName);
        Assert.Equal(1, (await Svc().GetOrderAsync(o.OrderId)).Value!.Summary.PackedManually);
        await using var db = _pg.NewContext();
        Assert.Equal(1, await db.PieceEvents.CountAsync(e => e.PieceId == pieces[0].Id && e.Type == "PackedManually"));
    }

    [Fact]
    public async Task Manual_handover_and_missing_do_not_block_required_handover()
    {
        var (o, pieces) = await ReleasedOrderAsync();
        await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "required");
        try
        {
            var order = await OrderAsync(o.OrderId);
            await Svc().CheckScanAsync(o.OrderId, o.StaffId, pieces[0].PieceCode, true);
            Assert.Equal("manual_ok", (await Svc().ManualCheckAsync(o.OrderId, pieces[1].Id, o.StaffId, "Scanner broken", true)).Value!.Outcome);
            Assert.Contains("1 not scanned", await Svc().HandoverBlockAsync(order));
            await Svc().MarkMissingAsync(pieces[2].Id, o.StaffId, new("cant_find", null));
            Assert.Null(await Svc().HandoverBlockAsync(order));
            var list = (await Svc().GetCheckListAsync(o.OrderId, handover: true))!;
            Assert.Equal("1 item held back (missing) — tell the customer we're looking for it.", list.Note);
            Assert.True((await Svc().GetPieceAsync(pieces[1].Id)).Value!.Piece.HandedOverManually);
        }
        finally { await _pg.SetConfigAsync(GarmentService.HandoverModeKey, "optional"); }
    }

    [Fact]
    public async Task Bag_label_scan_is_explained_not_rejected()
    {
        var (o, _) = await ReleasedOrderAsync();
        var label = (await Svc().GetBagLabelAsync(o.OrderId)).Value!;
        Assert.Equal(PieceCodes.OrderPayload(o.OrderId), label.Payload);
        Assert.Equal(3, label.GarmentCount);
        Assert.Equal("Test", label.CustomerFirstName);

        var parsed = PieceCodes.Parse(label.Payload);
        Assert.Equal(ScanKind.Order, parsed.Kind);
        Assert.Equal(o.OrderId, parsed.OrderId);
        Assert.True(parsed.IsBagLabel);

        var r = await Svc().CheckScanAsync(o.OrderId, o.StaffId, label.Payload, false);
        Assert.Equal("bag_label", r.Value!.Outcome);
        Assert.Equal(PieceCodes.BagLabelMessage, r.Value.Message);

        var scan = await Svc().ScanAsync(label.Payload);
        Assert.Equal("order", scan.Value!.Kind);
        Assert.Equal(o.OrderId, scan.Value.OrderId);

        await using var db = _pg.NewContext();
        var lookup = await new LookupService(db).LookupAsync(label.Payload);
        Assert.Equal("found", lookup.Outcome);
        Assert.Equal(o.OrderNumber, lookup.Order!.OrderNumber);
    }
}

[Collection("pg")]
public class PickupNoAcceptTests
{
    private readonly PostgresFixture _pg;
    public PickupNoAcceptTests(PostgresFixture pg) => _pg = pg;

    private async Task<SeededOrder> NewPickupAsync(DateTime createdAt)
    {
        var o = await _pg.SeedOrderAsync(OrderStatus.Confirmed, ("Wash + Iron", "clothes", "Shirt", 1));
        await using var db = _pg.NewContext();
        var order = await db.Orders.FirstAsync(x => x.Id == o.OrderId);
        order.CreatedAt = createdAt;
        order.IsUrgent = true;
        await db.SaveChangesAsync();
        return o;
    }

    private async Task<List<string>> RunAsync(StaffAlerts alerts, DateTime now)
    {
        await using var db = _pg.NewContext();
        return await PickupNoAcceptWorker.RunOnceAsync(db, alerts, null, now);
    }

    [Fact]
    public async Task Escalates_once_after_the_threshold_but_not_before_accepted_or_when_off()
    {
        await _pg.SetConfigAsync(PickupNoAcceptWorker.MinutesKey, "5");
        var now = DateTime.UtcNow;
        var late = await NewPickupAsync(now.AddMinutes(-6));
        var fresh = await NewPickupAsync(now.AddMinutes(-2));
        var accepted = await NewPickupAsync(now.AddMinutes(-10));
        await using (var db = _pg.NewContext())
        {
            var rider = new Rider { Id = Guid.NewGuid(), UserId = accepted.StaffId };
            db.Riders.Add(rider);
            db.OrderAssignments.Add(new OrderAssignment
            {
                Id = Guid.NewGuid(), OrderId = accepted.OrderId, RiderId = rider.Id,
                Type = AssignmentType.Pickup, Status = AssignmentStatus.Accepted,
            });
            await db.SaveChangesAsync();
        }

        var alerts = new StaffAlerts();
        var first = await RunAsync(alerts, now);
        Assert.Contains(late.OrderNumber, first);
        Assert.DoesNotContain(fresh.OrderNumber, first);
        Assert.DoesNotContain(accepted.OrderNumber, first);
        var alert = Assert.Single(alerts.Alerts, a => a.OrderId == late.OrderId);
        Assert.Equal("pickup_no_accept", alert.Type);
        Assert.Contains("No rider accepted · " + late.OrderNumber, alert.Title);
        Assert.Contains("Waiting", alert.Body);

        // Once per order.
        var second = await RunAsync(alerts, now.AddMinutes(1));
        Assert.DoesNotContain(late.OrderNumber, second);

        // The fresh one escalates once it passes the threshold…
        await _pg.SetConfigAsync(PickupNoAcceptWorker.MinutesKey, "0");
        Assert.Empty(await RunAsync(alerts, now.AddMinutes(10))); // …but not while switched off.
        await _pg.SetConfigAsync(PickupNoAcceptWorker.MinutesKey, "5");
        Assert.Contains(fresh.OrderNumber, await RunAsync(alerts, now.AddMinutes(10)));
    }
}
