namespace Pezvo.API.API.Endpoints;

using System.Security.Claims;
using Pezvo.API.API.Filters;
using Pezvo.API.Application.DTOs.Auth;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;

public static class AuthEndpoints
{
    public static RouteGroupBuilder MapAuthEndpoints(this IEndpointRouteBuilder routes)
    {
        var group = routes.MapGroup("/api/auth").WithTags("Auth");

        group.MapPost("/send-otp", async (SendOtpRequest request, IAuthService authService) =>
        {
            var result = await authService.SendOtpAsync(request);
            return result.ToResult();
        }).WithValidation<SendOtpRequest>().RequireRateLimiting("auth");

        group.MapPost("/login", async (LoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginWithOtpAsync(request);
            return result.ToResult();
        }).WithValidation<LoginRequest>().RequireRateLimiting("auth");

        group.MapPost("/email/send-otp", async (SendEmailOtpRequest request, IAuthService authService) =>
        {
            var result = await authService.SendEmailOtpAsync(request);
            return result.ToResult();
        }).WithValidation<SendEmailOtpRequest>().RequireRateLimiting("auth");

        group.MapPost("/email/verify", async (EmailLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginWithEmailOtpAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        // Operations-staff (rider / facility) email OTP login. Login-only:
        // accounts are provisioned by an admin via /api/admin/staff, never here.
        group.MapPost("/staff/send-otp", async (SendEmailOtpRequest request, IAuthService authService) =>
        {
            var result = await authService.SendStaffOtpAsync(request);
            return result.ToResult();
        }).WithValidation<SendEmailOtpRequest>().RequireRateLimiting("auth");

        group.MapPost("/staff/verify", async (EmailLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginStaffWithEmailOtpAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        // Ops app: registered staff sign in with phone + password (set by an
        // admin in Staff). Never creates an account.
        group.MapPost("/staff/password-login", async (StaffPasswordLoginRequest request, IAuthService authService) =>
            (await authService.LoginStaffWithPasswordAsync(request)).ToResult()).RequireRateLimiting("auth");

        group.MapPost("/staff/change-password", async (ChangePasswordRequest request, ClaimsPrincipal user, IAuthService authService) =>
            (await authService.ChangeStaffPasswordAsync(user.GetUserId(), request)).ToResult())
            .RequireAuthorization().RequireRateLimiting("auth");

        group.MapPost("/google", async (GoogleLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginWithGoogleAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        group.MapPost("/apple", async (AppleLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginWithAppleAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        group.MapPost("/refresh", async (RefreshTokenRequest request, IAuthService authService) =>
        {
            var result = await authService.RefreshTokenAsync(request.RefreshToken);
            return result.ToResult();
        });

        group.MapPost("/admin-login", async (AdminLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginAsAdminAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        // Admin email-OTP login (allowlisted). Primary admin login — only
        // AdminAuth:AllowedEmails may request/verify a code.
        group.MapPost("/admin/send-otp", async (SendEmailOtpRequest request, IAuthService authService) =>
        {
            var result = await authService.SendAdminOtpAsync(request);
            return result.ToResult();
        }).WithValidation<SendEmailOtpRequest>().RequireRateLimiting("auth");

        group.MapPost("/admin/verify", async (EmailLoginRequest request, IAuthService authService) =>
        {
            var result = await authService.LoginAdminWithEmailOtpAsync(request);
            return result.ToResult();
        }).RequireRateLimiting("auth");

        // POST /api/auth/logout — server-side half of signing out.
        // Clears the device's FCM token so push notifications stop reaching a
        // logged-out device, and revokes every outstanding refresh token so
        // the session can't be silently resumed. The access token itself stays
        // valid until it expires (stateless JWT) — the client discards it.
        group.MapPost("/logout", async (
            ClaimsPrincipal principal,
            IRepository<User> userRepo,
            IRepository<RefreshToken> refreshTokenRepo) =>
        {
            var idClaim = principal.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (!Guid.TryParse(idClaim, out var userId))
                return Result<object>.Unauthorized("Invalid token").ToResult();

            var user = await userRepo.GetByIdAsync(userId);
            if (user != null)
            {
                user.FcmToken = null;
                user.FcmTokenUpdatedAt = null;
                userRepo.Update(user);
            }

            var activeTokens = await refreshTokenRepo.FindAsync(
                t => t.UserId == userId && !t.IsRevoked);
            foreach (var token in activeTokens)
            {
                token.IsRevoked = true;
                refreshTokenRepo.Update(token);
            }

            await userRepo.SaveChangesAsync();

            return Result<object>.Success(new { loggedOut = true }).ToResult();
        }).RequireAuthorization();

        return group;
    }
}
