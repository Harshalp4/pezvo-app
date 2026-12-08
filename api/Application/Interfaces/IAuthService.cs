namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Auth;
using Pezvo.API.Application.DTOs.Common;

public interface IAuthService
{
    Task<Result<object>> SendOtpAsync(SendOtpRequest request);
    Task<Result<AuthResponse>> LoginWithOtpAsync(LoginRequest request);
    Task<Result<object>> SendEmailOtpAsync(SendEmailOtpRequest request);
    Task<Result<AuthResponse>> LoginWithEmailOtpAsync(EmailLoginRequest request);
    Task<Result<object>> SendStaffOtpAsync(SendEmailOtpRequest request);
    Task<Result<AuthResponse>> LoginStaffWithEmailOtpAsync(EmailLoginRequest request);
    Task<Result<AuthResponse>> LoginStaffWithPasswordAsync(StaffPasswordLoginRequest request);
    Task<Result<object>> ChangeStaffPasswordAsync(Guid userId, ChangePasswordRequest request);
    Task<Result<AuthResponse>> LoginWithGoogleAsync(GoogleLoginRequest request);
    Task<Result<AuthResponse>> LoginWithAppleAsync(AppleLoginRequest request);
    Task<Result<AuthResponse>> RefreshTokenAsync(string refreshToken);
    Task<Result<AuthResponse>> LoginAsAdminAsync(AdminLoginRequest request);
    Task<Result<object>> SendAdminOtpAsync(SendEmailOtpRequest request);
    Task<Result<AuthResponse>> LoginAdminWithEmailOtpAsync(EmailLoginRequest request);
}
