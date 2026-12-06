namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.User;
using Pezvo.API.Application.Interfaces;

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

            var contentType = file.ContentType?.ToLowerInvariant();
            if (contentType is not ("image/jpeg" or "image/jpg" or "image/png" or "image/webp"))
                return Results.BadRequest(ApiResponse.Fail("Invalid file type. Allowed: JPG, PNG, WEBP."));

            string url;
            try
            {
                using var stream = file.OpenReadStream();
                url = await blobService.UploadPhotoAsync(
                    stream, file.FileName, contentType ?? "image/jpeg", $"student-ids/{userId}/");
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
