namespace Pezvo.API.Application.DTOs.Auth;

public record SendOtpRequest(string Phone);
public record LoginRequest(
    string Phone,
    string Otp,
    string? FcmToken = null,
    string? Name = null,
    string? Email = null,
    string? ProfilePhotoUrl = null);
public record SendEmailOtpRequest(string Email);
public record EmailLoginRequest(string Email, string Otp, string? FcmToken = null);
public record GoogleLoginRequest(string IdToken, string? FcmToken = null);
// GivenName/FamilyName: Apple gives the name to the app (only on the first
// authorization), never in the token, so the app passes it along.
public record AppleLoginRequest(string IdentityToken, string? FcmToken = null, string? GivenName = null, string? FamilyName = null);
public record RefreshTokenRequest(string RefreshToken);
public record AdminLoginRequest(string Username, string Password);
public record AuthResponse(string AccessToken, string RefreshToken, UserProfileDto User, bool MustChangePassword = false);

/// <summary>Ops app: registered staff sign in with phone + password.</summary>
public record StaffPasswordLoginRequest(string Phone, string Password, string? FcmToken = null);

public record ChangePasswordRequest(string CurrentPassword, string NewPassword);

public record UserProfileDto(
    Guid Id,
    string Phone,
    string? Name,
    string? Email,
    string Role,
    bool IsStudentVerified,
    string ReferralCode,
    int CoinBalance,
    string? ProfilePhotoUrl,
    string? Gender = null,
    DateOnly? DateOfBirth = null,
    // Care & Service Terms version this user last accepted (null = never). The
    // app re-prompts when it differs from the current live version.
    string? AcceptedTermsVersion = null);
