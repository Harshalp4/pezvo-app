namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using Pezvo.API.Infrastructure.Data;

public static class AdminEndpoints
{
    public static RouteGroupBuilder MapAdminEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/admin").WithTags("Admin").RequireAuthorization("AdminOnly");

        // ── RBAC: enforce per-permission access centrally ──────────────────
        // Every admin request maps (method + path) → a required permission key.
        // A user's JWT carries one "perm" claim per granted key; the Admin role
        // holds "*" and passes everything. "/api/admin/me/*" needs only a valid
        // session (so any signed-in staff can load their own permissions/nav).
        group.AddEndpointFilter(async (ctx, next) =>
        {
            var http = ctx.HttpContext;
            var perms = http.User.FindAll("perm").Select(c => c.Value).ToHashSet();
            if (perms.Contains(Permissions.Wildcard))
                return await next(ctx);

            var path = http.Request.Path.Value ?? string.Empty;
            if (path.Contains("/admin/me/", StringComparison.OrdinalIgnoreCase))
                return await next(ctx);

            var required = Permissions.RequiredFor(http.Request.Method, path);
            if (required == null || perms.Contains(required))
                return await next(ctx);

            return Results.Json(
                new { success = false, message = "You don't have permission for this action.", data = (object?)null },
                statusCode: StatusCodes.Status403Forbidden);
        });

        group.MapGet("/dashboard", async (IAdminService adminService) =>
        {
            var result = await adminService.GetDashboardAsync();
            return result.ToResult();
        });

        group.MapPost("/assign-rider", async (AssignRiderRequest request, IAdminService adminService) =>
        {
            var result = await adminService.AssignRiderAsync(request);
            return result.ToResult();
        }).WithValidation<AssignRiderRequest>();

        group.MapGet("/customers", async (int page, int pageSize, string? search, IAdminService adminService) =>
        {
            var result = await adminService.GetCustomersAsync(page > 0 ? page : 1, pageSize > 0 ? Math.Min(pageSize, 50) : 10, search);
            return result.ToResult();
        });

        group.MapGet("/customers/{id:guid}", async (Guid id, IAdminService adminService) =>
        {
            var result = await adminService.GetCustomerDetailAsync(id);
            return result.ToResult();
        });

        // Disable a customer — blocks login on EVERY path (OTP / Google / Apple)
        // via the existing !IsActive guard in AuthService.
        // Pezvo Cash balance and the last 50 movements (credits and spends).
        group.MapGet("/customers/{id:guid}/wallet", async (Guid id, IWalletService wallet) =>
            (await wallet.GetWalletAsync(id)).ToResult());

        group.MapPatch("/customers/{id:guid}/disable", async (Guid id, AppDbContext db) =>
        {
            var u = await db.Users.FindAsync(id);
            if (u == null) return Results.NotFound(ApiResponse.Fail("Customer not found"));
            u.IsActive = false; u.UpdatedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { u.Id, u.IsActive, u.IsDeleted }));
        });

        group.MapPatch("/customers/{id:guid}/enable", async (Guid id, AppDbContext db) =>
        {
            var u = await db.Users.FindAsync(id);
            if (u == null) return Results.NotFound(ApiResponse.Fail("Customer not found"));
            if (u.IsDeleted) return Results.BadRequest(ApiResponse.Fail("Restore the deleted account first"));
            u.IsActive = true; u.UpdatedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { u.Id, u.IsActive, u.IsDeleted }));
        });

        // Soft delete — kept in the DB for records/order history but blocked from
        // login (IsActive forced false). Reversible via restore.
        group.MapDelete("/customers/{id:guid}", async (Guid id, AppDbContext db) =>
        {
            var u = await db.Users.FindAsync(id);
            if (u == null) return Results.NotFound(ApiResponse.Fail("Customer not found"));
            u.IsDeleted = true; u.DeletedAt = DateTime.UtcNow; u.IsActive = false; u.UpdatedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { u.Id, u.IsActive, u.IsDeleted }));
        });

        group.MapPatch("/customers/{id:guid}/restore", async (Guid id, AppDbContext db) =>
        {
            var u = await db.Users.FindAsync(id);
            if (u == null) return Results.NotFound(ApiResponse.Fail("Customer not found"));
            u.IsDeleted = false; u.DeletedAt = null; u.IsActive = true; u.UpdatedAt = DateTime.UtcNow;
            await db.SaveChangesAsync();
            return Results.Ok(ApiResponse<object>.Ok(new { u.Id, u.IsActive, u.IsDeleted }));
        });

        // Review queue for college-ID uploads. status: Pending (default), Approved,
        // Rejected or all. Storage is private, so photos come back as signed links.
        group.MapGet("/student-verifications", async (string? status, IAdminService adminService, IAzureBlobService blob) =>
        {
            var result = await adminService.GetStudentVerificationsAsync(status ?? "Pending");
            if (!result.IsSuccess) return result.ToResult();
            var signed = result.Value!.Select(v => v with
            {
                PhotoUrl = blob.IsOwnBlobUrl(v.PhotoUrl) ? blob.GenerateSasUrl(v.PhotoUrl, 60) : v.PhotoUrl
            }).ToList();
            return Results.Ok(ApiResponse<List<AdminStudentVerificationDto>>.Ok(signed));
        });

        group.MapPatch("/student-verifications/{id:guid}", async (Guid id, ReviewStudentVerificationRequest request, IAdminService adminService) =>
        {
            var result = await adminService.ReviewStudentVerificationAsync(id, request);
            return result.ToResult();
        });

        // Referrals to check: the friend's first order was delivered and the
        // reward waits for an admin to check the friend's mobile number.
        // status: AwaitingCheck (default), Pending, Completed, Rejected, Expired or all.
        // Full phone numbers only for staff who can manage customers.
        group.MapGet("/referrals", async (string? status, ClaimsPrincipal user, IReferralService referrals) =>
        {
            var perms = user.FindAll("perm").Select(c => c.Value).ToHashSet();
            var full = perms.Contains(Permissions.Wildcard) || perms.Contains("customers.manage");
            var result = await referrals.GetReferralsForCheckAsync(status, full);
            return result.ToResult();
        });

        group.MapGet("/referrals/count", async (IReferralService referrals) =>
            Results.Ok(ApiResponse<object>.Ok(new { awaitingCheck = await referrals.CountAwaitingCheckAsync() })));

        group.MapPost("/referrals/{id:guid}/approve", async (Guid id, ClaimsPrincipal user, IReferralService referrals) =>
        {
            var result = await referrals.ApproveReferralAsync(id, user.GetUserId());
            return result.ToResult();
        });

        group.MapPost("/referrals/{id:guid}/reject", async (Guid id, RejectReferralRequest request, ClaimsPrincipal user, IReferralService referrals) =>
        {
            var result = await referrals.RejectReferralAsync(id, user.GetUserId(), request.Reason);
            return result.ToResult();
        });

        group.MapGet("/slots", async (IAdminService adminService) =>
        {
            var result = await adminService.GetSlotsAsync();
            return result.ToResult();
        });

        group.MapPost("/slots", async (CreateSlotRequest request, IAdminService adminService) =>
        {
            var result = await adminService.CreateSlotAsync(request);
            return result.ToResult();
        }).WithValidation<CreateSlotRequest>();

        group.MapPatch("/slots/{id:guid}", async (Guid id, UpdateSlotRequest request, IAdminService adminService) =>
        {
            var result = await adminService.UpdateSlotAsync(id, request);
            return result.ToResult();
        });

        group.MapGet("/payments", async (int page, int pageSize, string? status, string? search, IAdminService adminService) =>
        {
            var result = await adminService.GetPaymentsAsync(page > 0 ? page : 1, pageSize > 0 ? Math.Min(pageSize, 50) : 10, status, search);
            return result.ToResult();
        });

        // ============================================================
        // Finance — P&L, Expenses, Payouts
        // ============================================================

        group.MapGet("/finance/pnl", async (int? days, IAdminService adminService) =>
        {
            var result = await adminService.GetPnlAsync(days is > 0 ? days.Value : 30);
            return result.ToResult();
        });

        group.MapGet("/finance/expenses", async (int page, int pageSize, string? category, IAdminService adminService) =>
        {
            var result = await adminService.GetExpensesAsync(page > 0 ? page : 1, pageSize > 0 ? Math.Min(pageSize, 50) : 15, category);
            return result.ToResult();
        });

        group.MapPost("/finance/expenses", async (CreateExpenseRequest request, IAdminService adminService) =>
        {
            var result = await adminService.CreateExpenseAsync(request);
            return result.ToResult();
        });

        group.MapPatch("/finance/expenses/{id:guid}", async (Guid id, UpdateExpenseRequest request, IAdminService adminService) =>
        {
            var result = await adminService.UpdateExpenseAsync(id, request);
            return result.ToResult();
        });

        group.MapDelete("/finance/expenses/{id:guid}", async (Guid id, IAdminService adminService) =>
        {
            var result = await adminService.DeleteExpenseAsync(id);
            return result.ToResult();
        });

        group.MapGet("/finance/payouts", async (int page, int pageSize, string? status, IAdminService adminService) =>
        {
            var result = await adminService.GetPayoutsAsync(page > 0 ? page : 1, pageSize > 0 ? Math.Min(pageSize, 50) : 15, status);
            return result.ToResult();
        });

        group.MapPost("/finance/payouts", async (CreatePayoutRequest request, IAdminService adminService) =>
        {
            var result = await adminService.CreatePayoutAsync(request);
            return result.ToResult();
        });

        group.MapPatch("/finance/payouts/{id:guid}", async (Guid id, UpdatePayoutStatusRequest request, IAdminService adminService) =>
        {
            var result = await adminService.UpdatePayoutStatusAsync(id, request);
            return result.ToResult();
        });

        group.MapGet("/finance/rider-summaries", async (DateOnly from, DateOnly to, IAdminService adminService) =>
        {
            var result = await adminService.GetRiderPayoutSummariesAsync(from, to);
            return result.ToResult();
        });

        group.MapGet("/orders", async (
            int? page,
            int? pageSize,
            string? search,
            string? status,
            Guid? storeId,
            string? range,
            DateTime? from,
            DateTime? to,
            bool? test,
            IAdminService adminService) =>
        {
            var result = await adminService.GetOrdersAsync(
                page.GetValueOrDefault(1) > 0 ? page.GetValueOrDefault(1) : 1,
                pageSize.GetValueOrDefault(25) > 0 ? Math.Min(pageSize.GetValueOrDefault(25), 100) : 25,
                search,
                status,
                storeId,
                range,
                from,
                to,
                test);
            return result.ToResult();
        });

        group.MapGet("/orders/{id:guid}", async (Guid id, IAdminService adminService,
            Application.Services.DeliverySlots.CustomerOrderExtras extras) =>
        {
            var result = await adminService.GetOrderDetailForAdminAsync(id);
            if (result.IsSuccess)
                result = Application.DTOs.Common.Result<Application.DTOs.Order.OrderDetailDto>.Success(
                    await extras.EnrichAsync(result.Value!));
            return result.ToResult();
        });

        // Hard-delete an order (clearing dummy/test data). Admin-only.
        group.MapDelete("/orders/{id:guid}", async (Guid id, IAdminService adminService, IOrderService orderService) =>
        {
            // Give back what an open order holds (coins, wallet, codes) first.
            await orderService.ReleaseBenefitsBeforeDeleteAsync(id);
            var result = await adminService.DeleteOrderAsync(id);
            return result.ToResult();
        });

        // Book a pickup on behalf of a customer over the phone (admin / telecaller).
        group.MapPost("/orders", async (
            System.Security.Claims.ClaimsPrincipal principal,
            Application.DTOs.Order.AdminCreateOrderRequest request,
            IOrderService orderService) =>
        {
            var result = await orderService.CreateOrderForCustomerAsync(principal.GetUserId(), request);
            return result.ToResult();
        });

        // ============================================================
        // Riders
        // ============================================================

        group.MapGet("/riders", async (
            int? page,
            int? pageSize,
            string? search,
            string? status,
            IAdminService adminService) =>
        {
            var result = await adminService.GetRidersForAdminAsync(
                page.GetValueOrDefault(1) > 0 ? page.GetValueOrDefault(1) : 1,
                pageSize.GetValueOrDefault(25) > 0 ? Math.Min(pageSize.GetValueOrDefault(25), 100) : 25,
                search,
                status);
            return result.ToResult();
        });

        group.MapGet("/riders/{id:guid}", async (Guid id, IAdminService adminService) =>
        {
            var result = await adminService.GetRiderDetailForAdminAsync(id);
            return result.ToResult();
        });

        group.MapPost("/riders", async (CreateAdminRiderRequest request, IAdminService adminService) =>
        {
            var result = await adminService.CreateRiderAsync(request);
            return result.ToResult();
        });

        group.MapPost("/riders/{id:guid}/approve", async (
            Guid id,
            ApproveRiderRequest request,
            IAdminService adminService) =>
        {
            var result = await adminService.ApproveRiderAsync(id, request ?? new ApproveRiderRequest(null));
            return result.ToResult();
        });

        group.MapPost("/riders/{id:guid}/reject", async (
            Guid id,
            RejectRiderRequest request,
            IAdminService adminService) =>
        {
            var result = await adminService.RejectRiderAsync(id, request);
            return result.ToResult();
        });

        group.MapPost("/riders/{id:guid}/suspend", async (
            Guid id,
            SuspendRiderRequest request,
            IAdminService adminService) =>
        {
            var result = await adminService.SuspendRiderAsync(id, request);
            return result.ToResult();
        });

        group.MapPost("/riders/{id:guid}/reinstate", async (
            Guid id,
            IAdminService adminService) =>
        {
            var result = await adminService.ReinstateRiderAsync(id);
            return result.ToResult();
        });

        group.MapPatch("/riders/{id:guid}/notes", async (
            Guid id,
            UpdateRiderNotesRequest request,
            IAdminService adminService) =>
        {
            var result = await adminService.UpdateRiderNotesAsync(id, request);
            return result.ToResult();
        });

        // ============================================================
        // Catalog (Services / Garments / Treatments)
        // ============================================================

        group.MapGet("/catalog/services", async (ICatalogAdminService catalog) =>
            (await catalog.GetServicesAsync()).ToResult());

        group.MapPost("/catalog/services", async (CreateServiceRequest request, ICatalogAdminService catalog) =>
            (await catalog.CreateServiceAsync(request)).ToResult());

        group.MapPatch("/catalog/services/{id:guid}", async (Guid id, UpdateServiceRequest request, ICatalogAdminService catalog) =>
            (await catalog.UpdateServiceAsync(id, request)).ToResult());

        // Care levels (Regular / Premium / Premium Express) for one service:
        // on/off switch, the three levels, and per-item price overrides.
        group.MapGet("/catalog/services/{id:guid}/care-levels", async (Guid id,
            Application.Services.CareLevels.CareLevelAdminService care) =>
            (await care.GetAsync(id)).ToResult());

        group.MapPut("/catalog/services/{id:guid}/care-levels", async (Guid id, UpdateCareLevelsRequest request,
            Application.Services.CareLevels.CareLevelAdminService care) =>
            (await care.UpdateAsync(id, request)).ToResult());

        // Before/after picture for a level's compare sheet. Form field: file
        // (JPG / PNG / WebP). Returns the URL to save as the level's ImageUrl.
        group.MapPost("/catalog/services/{id:guid}/care-levels/image", async (Guid id, HttpRequest request,
            IAzureBlobService blob) =>
        {
            if (!request.HasFormContentType)
                return Results.BadRequest(ApiResponse.Fail("Expected multipart form data"));
            var file = (await request.ReadFormAsync()).Files.GetFile("file");
            if (file == null || file.Length == 0)
                return Results.BadRequest(ApiResponse.Fail("Choose a picture to upload"));
            var contentType = (file.ContentType ?? string.Empty).ToLowerInvariant();
            if (!BannerPolicy.ImageContentTypes.Contains(contentType))
                return Results.BadRequest(ApiResponse.Fail("Picture must be JPG, PNG or WebP"));
            if (file.Length > BannerPolicy.MaxImageBytes)
                return Results.BadRequest(ApiResponse.Fail($"Picture must be under {BannerPolicy.MaxImageBytes / 1024 / 1024} MB."));
            using var stream = file.OpenReadStream();
            var url = await blob.UploadMediaAsync(stream, file.FileName, contentType, $"care-levels/{id:N}/",
                BannerPolicy.MaxImageBytes, BannerPolicy.ImageContentTypes);
            return Results.Ok(ApiResponse<BannerUploadResponse>.Ok(
                new BannerUploadResponse(url, "image", contentType, file.Length, null, null)));
        }).DisableAntiforgery();

        group.MapPut("/catalog/services/{id:guid}/care-levels/{code}/prices/{garmentTypeId:guid}", async (
            Guid id, string code, Guid garmentTypeId, SetCareItemPriceRequest request,
            Application.Services.CareLevels.CareLevelAdminService care) =>
            (await care.SetItemPriceAsync(id, code, garmentTypeId, request)).ToResult());

        group.MapGet("/catalog/garments", async (Guid? serviceId, ICatalogAdminService catalog) =>
            (await catalog.GetGarmentsAsync(serviceId)).ToResult());

        group.MapPost("/catalog/garments", async (CreateGarmentRequest request, ICatalogAdminService catalog) =>
            (await catalog.CreateGarmentAsync(request)).ToResult());

        group.MapPatch("/catalog/garments/{id:guid}", async (Guid id, UpdateGarmentRequest request, ICatalogAdminService catalog) =>
            (await catalog.UpdateGarmentAsync(id, request)).ToResult());

        group.MapDelete("/catalog/garments/{id:guid}", async (Guid id, ICatalogAdminService catalog) =>
            (await catalog.DeleteGarmentAsync(id)).ToResult());

        group.MapGet("/catalog/treatments", async (Guid? serviceId, ICatalogAdminService catalog) =>
            (await catalog.GetTreatmentsAsync(serviceId)).ToResult());

        group.MapPost("/catalog/treatments", async (CreateTreatmentRequest request, ICatalogAdminService catalog) =>
            (await catalog.CreateTreatmentAsync(request)).ToResult());

        group.MapPatch("/catalog/treatments/{id:guid}", async (Guid id, UpdateTreatmentRequest request, ICatalogAdminService catalog) =>
            (await catalog.UpdateTreatmentAsync(id, request)).ToResult());

        // ============================================================
        // Roles & Access (RBAC) — admin-managed roles/permissions
        // ============================================================

        // The permission catalog (areas → capabilities) for the Roles UI.
        group.MapGet("/permissions/catalog", () =>
            Results.Ok(new { success = true, message = (string?)null, data = Permissions.Catalog }));

        // The current user's own permissions + role — used by the frontend to
        // build the nav/route guards. Reachable by any signed-in staff member.
        group.MapGet("/me/permissions", (HttpContext http) =>
        {
            var perms = http.User.FindAll("perm").Select(c => c.Value).ToList();
            var role = http.User.FindFirst("admin_role")?.Value ?? "Admin";
            return Results.Ok(new { success = true, message = (string?)null, data = new { role, permissions = perms } });
        });

        group.MapGet("/roles", async (IRbacService rbac) =>
            Results.Ok(new { success = true, message = (string?)null, data = await rbac.GetRolesAsync() }));

        group.MapPut("/roles", async (List<RoleDef> roles, IRbacService rbac) =>
        {
            await rbac.SaveRolesAsync(roles);
            return Results.Ok(new { success = true, message = "Roles saved", data = await rbac.GetRolesAsync() });
        });

        return group;
    }
}
