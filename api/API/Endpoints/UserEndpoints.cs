namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.User;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;

public static class UserEndpoints
{
    public static RouteGroupBuilder MapUserEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/users").WithTags("Users").RequireAuthorization();

        group.MapGet("/me", async (ClaimsPrincipal user, IUserService userService) =>
        {
            var userId = user.GetUserId();
            var result = await userService.GetProfileAsync(userId);
            return result.ToResult();
        });

        group.MapPut("/me", async (ClaimsPrincipal user, UpdateProfileRequest request, IUserService userService) =>
        {
            var userId = user.GetUserId();
            var result = await userService.UpdateProfileAsync(userId, request);
            return result.ToResult();
        }).WithValidation<UpdateProfileRequest>();

        // Accepts the college-ID photo as multipart/form-data (field "file"),
        // uploads it to blob storage, then records the resulting URL. The app
        // sends the raw file (like pickup photos), so this endpoint must consume
        // multipart — binding a JSON body here returned 415 Unsupported Media Type.
        group.MapPost("/student-verify", async (
            HttpRequest httpRequest,
            ClaimsPrincipal user,
            IUserService userService,
            IAzureBlobService blobService) =>
        {
            var userId = user.GetUserId();

            if (!httpRequest.HasFormContentType)
                return Results.BadRequest(ApiResponse.Fail("Upload the college ID as multipart/form-data."));

            var form = await httpRequest.ReadFormAsync();
            var file = form.Files.GetFile("file") ?? form.Files.FirstOrDefault();
            if (file == null || file.Length == 0)
                return Results.BadRequest(ApiResponse.Fail("No college ID photo provided."));

            if (file.Length > 5 * 1024 * 1024)
                return Results.BadRequest(ApiResponse.Fail("File exceeds the 5MB limit."));

            // Check the real bytes: the app's upload arrives as
            // application/octet-stream, which used to be rejected outright.
            await using var stream = file.OpenReadStream();
            var contentType = await ImageSniff.DetectAsync(stream);
            if (contentType == null)
                return Results.BadRequest(ApiResponse.Fail("Invalid file type. Allowed: JPG, PNG, WEBP."));

            // Don't store a photo we'd only turn away.
            var current = await userService.GetStudentVerificationStatusAsync(userId);
            if (current.Value?.IsVerified == true)
                return Results.BadRequest(ApiResponse.Fail("You're already verified as a student."));
            if (current.Value?.Status == "Pending")
                return Results.BadRequest(ApiResponse.Fail("A verification request is already pending"));

            string url;
            try
            {
                var ext = contentType switch { "image/png" => ".png", "image/webp" => ".webp", _ => ".jpg" };
                url = await blobService.UploadPhotoAsync(
                    stream, "college_id" + ext, contentType, $"student-ids/{userId}/");
            }
            catch (Exception)
            {
                // Storage outage: tell the customer to retry instead of a bare 500.
                return Results.Json(ApiResponse.Fail("Couldn't upload your college ID right now. Please try again in a few minutes."),
                    statusCode: StatusCodes.Status503ServiceUnavailable);
            }

            var result = await userService.SubmitStudentVerificationAsync(userId, new StudentVerifyRequest(url));
            return result.ToResult();
        }).DisableAntiforgery();

        // Where the customer's student verification stands, so the app can show
        // "under review" / "rejected: reason" / "verified" after a restart.
        group.MapGet("/student-verify", async (ClaimsPrincipal user, IUserService userService) =>
        {
            var result = await userService.GetStudentVerificationStatusAsync(user.GetUserId());
            return result.ToResult();
        });

        group.MapGet("/savings", async (ClaimsPrincipal user, IUserService userService) =>
        {
            var userId = user.GetUserId();
            var result = await userService.GetSavingsAsync(userId);
            return result.ToResult();
        });

        group.MapPatch("/me/fcm-token", async (ClaimsPrincipal user, FcmTokenRequest request, IUserService userService) =>
        {
            var userId = user.GetUserId();
            var result = await userService.UpdateFcmTokenAsync(userId, request.Token);
            return result.ToResult();
        });

        // POST /api/users/me/test-alert — ops app "Test alarm". Sends the SAME
        // data-only, high-priority FCM job message as a real new-job push
        // (shared builder in NotificationService), but only to the caller's
        // own registered device(s). Staff roles only.
        // 200 → { sent, failed, reasons[], message } from Firebase's per-token
        // results; 400 when this user has no registered device.
        group.MapPost("/me/test-alert", async (ClaimsPrincipal user, INotificationService notifications) =>
        {
            var result = await notifications.SendTestJobAlertAsync(user.GetUserId());
            if (result.Sent == 0 && result.Failed == 0)
                return Results.BadRequest(ApiResponse.Fail(result.Message));
            return Results.Ok(ApiResponse<TestAlertResult>.Ok(result));
        }).RequireAuthorization(p => p.RequireRole("Rider", "Operator", "FacilityStaff", "Admin"));

        // Account deletion (App Store Guideline 5.1.1(v) + DPDP/GDPR): permanently
        // anonymises the caller's account and blocks future login.
        group.MapDelete("/me", async (ClaimsPrincipal user, IUserService userService) =>
        {
            var userId = user.GetUserId();
            var result = await userService.DeleteAccountAsync(userId);
            return result.ToResult();
        });

        return group;
    }
}
