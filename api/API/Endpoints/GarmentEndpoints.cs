namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Microsoft.AspNetCore.Mvc;
using Pezvo.API.API.Extensions;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Garments;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services.Garments;
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.Processing;

/// <summary>
/// Garment-level tracking for the facility (pilot). Same auth as the other
/// facility endpoints: FacilityStaff, Operator (carries the FacilityStaff
/// claim) and Admin. Knowing a tag code grants nothing without this auth.
///
/// Retryable mutations accept an <c>Idempotency-Key</c> header; a retried
/// request with the same key never records a second event.
/// </summary>
public static class GarmentEndpoints
{
    public static RouteGroupBuilder MapGarmentEndpoints(this IEndpointRouteBuilder routes)
    {
        var g = routes.MapGroup("/api/facility").WithTags("Garments").RequireAuthorization("FacilityStaffOnly").RequireFacilityDesk();

        // Current tagging mode (off | optional | required), so the shop board
        // can offer "Create tags" only when tagging is on. Read-only.
        g.MapGet("/garments/mode", async (IGarmentService svc) =>
            Result<GarmentModeDto>.Success(new GarmentModeDto(await svc.GetModeAsync())).ToResult());

        // Everything the Garment tags screen needs for one order.
        g.MapGet("/orders/{id:guid}/garments", async (Guid id, IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.GetOrderAsync(id), blob).ToResult());

        // Step 1: received counts vs the bill. Differences are logged, never
        // applied to the bill automatically.
        g.MapPost("/orders/{id:guid}/garments/count", async (Guid id, CountCheckRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.RecordCountAsync(id, user.GetUserId(), req), blob).ToResult());

        g.MapPost("/garments/discrepancies/{id:guid}/resolve", async (Guid id, ResolveDiscrepancyRequest req,
            ClaimsPrincipal user, IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.ResolveDiscrepancyAsync(id, user.GetUserId(), req), blob).ToResult());

        // Step 2: create one piece per unit of quantity. Safe to call again:
        // it only fills what's missing and can never duplicate.
        g.MapPost("/orders/{id:guid}/garments/generate", async (Guid id, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.GenerateAsync(id, user.GetUserId()), blob).ToResult());

        g.MapGet("/garments/{pieceId:guid}", async (Guid pieceId, IGarmentService svc, IAzureBlobService blob) =>
        {
            var r = await svc.GetPieceAsync(pieceId);
            if (!r.IsSuccess) return r.ToResult();
            var d = r.Value!;
            return Result<PieceDetailDto>.Success(d with
            {
                Piece = Sas(d.Piece, blob),
                Components = d.Components.Select(c => Sas(c, blob)).ToList(),
            }).ToResult();
        });

        g.MapPatch("/garments/{pieceId:guid}", async (Guid pieceId, UpdatePieceRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.UpdateDetailsAsync(pieceId, user.GetUserId(), req), blob).ToResult());

        g.MapPost("/garments/{pieceId:guid}/components", async (Guid pieceId, AddComponentRequest req,
            ClaimsPrincipal user, IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.AddComponentAsync(pieceId, user.GetUserId(), req), blob).ToResult());

        g.MapPost("/garments/{pieceId:guid}/void", async (Guid pieceId, VoidPieceRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.VoidAsync(pieceId, user.GetUserId(), req), blob).ToResult());

        // Condition photo at intake (multipart field "photo"). Same limits and
        // re-encoding as pickup photos.
        g.MapPost("/garments/{pieceId:guid}/photos", async (Guid pieceId, HttpRequest request, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
        {
            if (!request.HasFormContentType)
                return Results.BadRequest(ApiResponse.Fail("Content-Type must be multipart/form-data"));
            var file = (await request.ReadFormAsync()).Files.GetFile("photo");
            if (file == null) return Results.BadRequest(ApiResponse.Fail("No photo provided"));
            if (file.Length > 5 * 1024 * 1024) return Results.BadRequest(ApiResponse.Fail("Photo exceeds 5MB"));
            if (file.ContentType?.ToLowerInvariant() is not ("image/jpeg" or "image/png" or "image/webp"))
                return Results.BadRequest(ApiResponse.Fail("Photo must be jpeg, png or webp"));

            using var input = file.OpenReadStream();
            using var image = await Image.LoadAsync(input);
            if (image.Width > 1200) image.Mutate(x => x.Resize(1200, (int)(image.Height * (1200.0 / image.Width))));
            using var output = new MemoryStream();
            await image.SaveAsJpegAsync(output);
            output.Position = 0;
            var url = await blob.UploadPhotoAsync(output, file.FileName, "image/jpeg", $"garment-photos/{pieceId}/");
            return Sas(await svc.AddPhotoAsync(pieceId, user.GetUserId(), url), blob).ToResult();
        }).DisableAntiforgery();

        // The app reports what happened after handing labels to a printer or
        // the preview. "submitted" is NOT proof a label physically exists —
        // only a scan of the attached tag verifies it.
        g.MapPost("/garments/print", async (RecordPrintRequest req, ClaimsPrincipal user,
            [FromHeader(Name = "Idempotency-Key")] string? key, IGarmentService svc, IAzureBlobService blob) =>
        {
            var r = await svc.RecordPrintAsync(user.GetUserId(), req, Key(key));
            if (!r.IsSuccess) return r.ToResult();
            return Result<List<PieceDto>>.Success(r.Value!.Select(p => Sas(p, blob)).ToList()).ToResult();
        });

        // Step 3: scan each attached tag. Only a tag of THIS order verifies.
        g.MapPost("/orders/{id:guid}/garments/verify-tag", async (Guid id, VerifyTagRequest req, ClaimsPrincipal user,
            [FromHeader(Name = "Idempotency-Key")] string? key, IGarmentService svc) =>
            (await svc.VerifyTagAsync(id, user.GetUserId(), req, Key(key))).ToResult());

        // Step 4: every piece verified → release into processing. For an order
        // still at PickedUp this also completes facility intake (same rules as
        // accept-intake), so the legacy accept button isn't needed.
        g.MapPost("/orders/{id:guid}/garments/release", async (Guid id, ClaimsPrincipal user,
            IGarmentService svc, IRealtimePusher pusher, IAzureBlobService blob,
            Pezvo.API.Application.Services.DeliverySlots.GarmentsReceivedNotifier receivedNotifier) =>
        {
            var r = await svc.ReleaseAsync(id, user.GetUserId());
            if (!r.IsSuccess) return Result<GarmentOrderDto>.Failure(r.Error!, r.StatusCode).ToResult();
            var (order, moved) = r.Value;
            // Intake done: "We received your N garments" — once per order.
            await receivedNotifier.NotifyOnceAsync(id);
            if (moved)
            {
                _ = pusher.PushToUserAsync(await svc.OrderOwnerAsync(id), "OrderUpdated", new
                {
                    orderId = order.OrderId,
                    orderNumber = order.OrderNumber,
                    status = order.OrderStatus,
                    facilityStage = order.FacilityStage,
                });
            }
            return Sas(Result<GarmentOrderDto>.Success(order), blob).ToResult();
        });

        // Pack check: before Ready, scan every tag going into the bag.
        g.MapGet("/orders/{id:guid}/garments/pack", async (Guid id, IGarmentService svc, IAzureBlobService blob) =>
        {
            var list = await svc.GetCheckListAsync(id, handover: false);
            return list == null ? Result<CheckListDto>.NotFound("Order not found").ToResult()
                : Result<CheckListDto>.Success(SasCheck(list, blob)).ToResult();
        });

        g.MapPost("/orders/{id:guid}/garments/pack-scan", async (Guid id, CheckScanRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            SasCheck(await svc.CheckScanAsync(id, user.GetUserId(), req.Code, handover: false), blob).ToResult());

        // Can't scan the tag: check this garment into the bag by hand (reason required).
        g.MapPost("/orders/{id:guid}/garments/{pieceId:guid}/pack-manual", async (Guid id, Guid pieceId,
            ManualCheckRequest req, ClaimsPrincipal user, IGarmentService svc, IAzureBlobService blob) =>
            SasCheck(await svc.ManualCheckAsync(id, pieceId, user.GetUserId(), req.Reason, handover: false), blob).ToResult());

        // Missing garment: stops blocking Ready; operators and admins get a loud alert.
        g.MapPost("/garments/{pieceId:guid}/missing", async (Guid pieceId, MarkMissingRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.MarkMissingAsync(pieceId, user.GetUserId(), req), blob).ToResult());

        g.MapPost("/garments/{pieceId:guid}/missing-photo", async (Guid pieceId, HttpRequest request, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
        {
            var (url, error) = await UploadPhotoAsync(request, blob, $"garment-missing/{pieceId}/");
            if (error != null) return error;
            return Sas(await svc.SetMissingPhotoAsync(pieceId, user.GetUserId(), url!), blob).ToResult();
        }).DisableAntiforgery();

        g.MapPost("/garments/{pieceId:guid}/found", async (Guid pieceId, MarkFoundRequest? req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            SasFound(await svc.MarkFoundAsync(pieceId, user.GetUserId(), req?.Note), blob).ToResult());

        g.MapPost("/garments/{pieceId:guid}/returned", async (Guid pieceId, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            Sas(await svc.MarkReturnedAsync(pieceId, user.GetUserId()), blob).ToResult());

        // Order bag label (QR pezvo:v1:order:<id>), printed at intake and on demand.
        g.MapGet("/orders/{id:guid}/bag-label", async (Guid id, IGarmentService svc) =>
            (await svc.GetBagLabelAsync(id)).ToResult());

        // Typed lookup for the scanner: garment tag, typed piece code or order
        // number. Always 200 with a kind so the app can explain each failure.
        g.MapPost("/scan", async (ScanRequest req, ClaimsPrincipal user, IGarmentService svc, IAzureBlobService blob) =>
        {
            var r = await svc.ScanAsync(req.Code, user.GetUserId());
            var v = r.Value!;
            return Result<ScanResultDto>.Success(v.Piece == null ? v : v with { Piece = Sas(v.Piece, blob) }).ToResult();
        });

        return g;
    }

    internal static async Task<(string? Url, IResult? Error)> UploadPhotoAsync(HttpRequest request, IAzureBlobService blob, string folder)
    {
        if (!request.HasFormContentType)
            return (null, Results.BadRequest(ApiResponse.Fail("Content-Type must be multipart/form-data")));
        var file = (await request.ReadFormAsync()).Files.GetFile("photo");
        if (file == null) return (null, Results.BadRequest(ApiResponse.Fail("No photo provided")));
        if (file.Length > 5 * 1024 * 1024) return (null, Results.BadRequest(ApiResponse.Fail("Photo exceeds 5MB")));
        if (file.ContentType?.ToLowerInvariant() is not ("image/jpeg" or "image/png" or "image/webp"))
            return (null, Results.BadRequest(ApiResponse.Fail("Photo must be jpeg, png or webp")));
        using var input = file.OpenReadStream();
        using var image = await Image.LoadAsync(input);
        if (image.Width > 1200) image.Mutate(x => x.Resize(1200, (int)(image.Height * (1200.0 / image.Width))));
        using var output = new MemoryStream();
        await image.SaveAsJpegAsync(output);
        output.Position = 0;
        return (await blob.UploadPhotoAsync(output, file.FileName, "image/jpeg", folder), null);
    }

    internal static Result<CheckScanResultDto> SasCheck(Result<CheckScanResultDto> r, IAzureBlobService blob) =>
        r.IsSuccess ? Result<CheckScanResultDto>.Success(SasCheck(r.Value!, blob)) : r;

    internal static CheckScanResultDto SasCheck(CheckScanResultDto d, IAzureBlobService blob) =>
        d with { Pieces = SasCheckPieces(d.Pieces, blob) };

    internal static CheckListDto SasCheck(CheckListDto d, IAzureBlobService blob) =>
        d with { Pieces = SasCheckPieces(d.Pieces, blob) };

    private static List<CheckPieceDto> SasCheckPieces(List<CheckPieceDto> pieces, IAzureBlobService blob) =>
        pieces.Select(p => p.PhotoUrl == null ? p : p with { PhotoUrl = SafeSas(p.PhotoUrl, blob) }).ToList();

    internal static Result<FoundResultDto> SasFound(Result<FoundResultDto> r, IAzureBlobService blob) =>
        r.IsSuccess ? Result<FoundResultDto>.Success(r.Value! with { Piece = Sas(r.Value.Piece, blob) }) : r;

    private static string? Key(string? k)
    {
        k = k?.Trim();
        return string.IsNullOrEmpty(k) ? null : (k.Length > 60 ? k[..60] : k);
    }

    internal static PieceDto Sas(PieceDto p, IAzureBlobService blob)
    {
        if (p.PhotoUrls.Count > 0) p = p with { PhotoUrls = p.PhotoUrls.Select(u => SafeSas(u, blob)).ToList() };
        if (p.MissingPhotoUrl != null) p = p with { MissingPhotoUrl = SafeSas(p.MissingPhotoUrl, blob) };
        return p;
    }

    internal static string SafeSas(string url, IAzureBlobService blob)
    {
        try { return blob.GenerateSasUrl(url); } catch { return url; }
    }

    internal static Result<PieceDto> Sas(Result<PieceDto> r, IAzureBlobService blob) =>
        r.IsSuccess ? Result<PieceDto>.Success(Sas(r.Value!, blob)) : r;

    private static Result<GarmentOrderDto> Sas(Result<GarmentOrderDto> r, IAzureBlobService blob) =>
        r.IsSuccess
            ? Result<GarmentOrderDto>.Success(r.Value! with { Pieces = r.Value.Pieces.Select(p => Sas(p, blob)).ToList() })
            : r;
}

public sealed record GarmentModeDto(string Mode);

public sealed record CheckScanRequest(string? Code);

public sealed record AdminGarmentsDto(GarmentOrderDto Order, string HandoverMode);

public static class AdminGarmentEndpoints
{
    /// <summary>Read-only garment tags for the admin order page.</summary>
    public static void MapAdminGarmentEndpoints(this IEndpointRouteBuilder routes)
    {
        routes.MapGet("/api/admin/orders/{id:guid}/garments", async (Guid id, IGarmentService svc, IAzureBlobService blob) =>
        {
            var r = await svc.GetOrderAsync(id);
            if (!r.IsSuccess) return Result<AdminGarmentsDto>.Failure(r.Error!, r.StatusCode).ToResult();
            var o = r.Value!;
            o = o with { Pieces = o.Pieces.Select(p => GarmentEndpoints.Sas(p, blob)).ToList() };
            return Result<AdminGarmentsDto>.Success(new AdminGarmentsDto(o, await svc.GetHandoverModeAsync())).ToResult();
        }).RequireAuthorization("AdminOnly").WithTags("Garments");

        // Missing / found / lost / returned from the admin order page and lookup.
        // RBAC: GET → orders.view, POST → orders.edit (path /admin/orders).
        var a = routes.MapGroup("/api/admin/orders").WithTags("Garments")
            .RequireAuthorization("AdminOnly").AddEndpointFilter(RbacEndpointFilter.Enforce);

        a.MapGet("/{id:guid}/bag-label", async (Guid id, IGarmentService svc) =>
            (await svc.GetBagLabelAsync(id)).ToResult());

        a.MapGet("/missing-items", async (IGarmentService svc, IAzureBlobService blob) =>
            Result<List<MissingItemDto>>.Success((await svc.GetMissingItemsAsync()).Select(m => m with
            {
                PhotoUrl = m.PhotoUrl == null ? null : GarmentEndpoints.SafeSas(m.PhotoUrl, blob),
                MissingPhotoUrl = m.MissingPhotoUrl == null ? null : GarmentEndpoints.SafeSas(m.MissingPhotoUrl, blob),
            }).ToList()).ToResult());

        a.MapPost("/garments/{pieceId:guid}/missing", async (Guid pieceId, MarkMissingRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            GarmentEndpoints.Sas(await svc.MarkMissingAsync(pieceId, user.GetUserId(), req), blob).ToResult());

        a.MapPost("/garments/{pieceId:guid}/found", async (Guid pieceId, MarkFoundRequest? req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            GarmentEndpoints.SasFound(await svc.MarkFoundAsync(pieceId, user.GetUserId(), req?.Note, "admin"), blob).ToResult());

        a.MapPost("/garments/{pieceId:guid}/lost", async (Guid pieceId, ConfirmLostRequest req, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            GarmentEndpoints.Sas(await svc.ConfirmLostAsync(pieceId, user.GetUserId(), req.Resolution), blob).ToResult());

        a.MapPost("/garments/{pieceId:guid}/returned", async (Guid pieceId, ClaimsPrincipal user,
            IGarmentService svc, IAzureBlobService blob) =>
            GarmentEndpoints.Sas(await svc.MarkReturnedAsync(pieceId, user.GetUserId()), blob).ToResult());
    }
}
