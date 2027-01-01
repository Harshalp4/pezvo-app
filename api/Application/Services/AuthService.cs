namespace Pezvo.API.Application.Services;

using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Configuration;
using Microsoft.IdentityModel.Tokens;
using Pezvo.API.Application.DTOs.Auth;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public class AuthService : IAuthService
{
    private readonly IRepository<User> _userRepo;
    private readonly AppDbContext _context;
    private readonly IConfiguration _config;
    private readonly ISmsOtpService _sms;
    private readonly IEmailOtpService _email;
    private readonly IMemoryCache _cache;
    private readonly IRbacService _rbac;
    private readonly IWalletService _wallet;
    private readonly ILogger<AuthService> _logger;

    // Shared client for fetching Apple's public JWKS (Sign in with Apple).
    private static readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(15) };

    public AuthService(
        IRepository<User> userRepo,
        AppDbContext context,
        IConfiguration config,
        ISmsOtpService sms,
        IEmailOtpService email,
        IMemoryCache cache,
        IRbacService rbac,
        IWalletService wallet,
        ILogger<AuthService> logger)
    {
        _wallet = wallet;
        _userRepo = userRepo;
        _context = context;
        _config = config;
        _sms = sms;
        _email = email;
        _cache = cache;
        _rbac = rbac;
        _logger = logger;
    }

    public async Task<Result<object>> SendOtpAsync(SendOtpRequest request)
    {
        var phone = NormalizePhone(request.Phone);
        // Per-number send limit (the per-IP limit can be spread across IPs).
        var sends = _cache.GetOrCreate($"phone_otp_sends:{phone}", e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromHours(1);
            return new OtpCounter();
        })!;
        if (Interlocked.Increment(ref sends.Value) > 5)
            return Result<object>.Failure("Too many codes requested. Please try again in an hour.");
        var result = await _sms.SendOtpAsync(phone);
        if (result.Success) _cache.Remove($"phone_otp_fails:{phone}");
        if (!result.Success)
            return Result<object>.Failure(result.Error ?? "Failed to send OTP");
        return Result<object>.Success(new { message = "OTP sent" });
    }

    public async Task<Result<AuthResponse>> LoginWithOtpAsync(LoginRequest request)
    {
        var phone = NormalizePhone(request.Phone);

        // After 5 wrong codes the number must request a new code, so a 6-digit
        // code can't be guessed while it is valid.
        var failsKey = $"phone_otp_fails:{phone}";
        var fails = _cache.GetOrCreate(failsKey, e =>
        {
            e.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(30);
            return new OtpCounter();
        })!;
        if (Volatile.Read(ref fails.Value) >= 5)
            return Result<AuthResponse>.Unauthorized("Too many wrong codes. Please request a new code.");

        var verify = await _sms.VerifyOtpAsync(phone, request.Otp);
        if (!verify.Success)
        {
            Interlocked.Increment(ref fails.Value);
            _logger.LogWarning("OTP verification failed for {Phone}: {Error}", phone, verify.Error);
            return Result<AuthResponse>.Unauthorized(verify.Error ?? "Invalid OTP");
        }
        _cache.Remove(failsKey);

        var user = await _userRepo.FirstOrDefaultAsync(u => u.Phone == phone);
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = $"msg91_{phone}",
                Phone = phone,
                Name = request.Name,
                Email = request.Email,
                ProfilePhotoUrl = request.ProfilePhotoUrl,
                ReferralCode = GenerateReferralCode(),
                Role = UserRole.Customer
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("New user created via OTP: {UserId} with phone {Phone}", user.Id, phone);

            // Welcome money: ₹300 (admin: welcome_wallet_amount) in the wallet.
            await _wallet.GrantWelcomeCreditAsync(user.Id);

            // Welcome offer: one-time first-order coupon (acquisition incentive).
            // Reuses the existing coupon engine; values are config-driven so they
            // can be tuned without a code change. Loyalty coins are unaffected.
            var welcome = _config.GetSection("WelcomeOffer");
            if (welcome.GetValue("Enabled", true))
            {
                _context.Coupons.Add(new Coupon
                {
                    Id = Guid.NewGuid(),
                    UserId = user.Id,
                    Code = (welcome.GetValue("Code", "WELCOME150") ?? "WELCOME150")
                        .Trim().ToUpperInvariant(),
                    Type = RewardType.FlatDiscount,
                    Value = welcome.GetValue("FlatDiscount", 150m),
                    MinOrderAmount = welcome.GetValue("MinOrderAmount", 299m),
                    Source = "welcome",
                    IsUsed = false,
                    ExpiresAt = DateTime.UtcNow.AddDays(welcome.GetValue("ExpiryDays", 30)),
                    CreatedAt = DateTime.UtcNow,
                });
                await _context.SaveChangesAsync();
                _logger.LogInformation("Welcome coupon issued to new user {UserId}", user.Id);
            }
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        var needsUpdate = false;
        if (request.FcmToken != null)
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = DateTime.UtcNow;
            needsUpdate = true;
        }
        if (request.Name != null && user.Name == null) { user.Name = request.Name; needsUpdate = true; }
        if (request.Email != null && user.Email == null) { user.Email = request.Email; needsUpdate = true; }
        if (request.ProfilePhotoUrl != null && user.ProfilePhotoUrl == null) { user.ProfilePhotoUrl = request.ProfilePhotoUrl; needsUpdate = true; }

        if (needsUpdate)
        {
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    public async Task<Result<object>> SendEmailOtpAsync(SendEmailOtpRequest request)
    {
        var email = NormalizeEmail(request.Email);
        var result = await _email.SendOtpAsync(email);
        if (!result.Success)
            return Result<object>.Failure(result.Error ?? "Failed to send OTP");
        return Result<object>.Success(new { message = "OTP sent" });
    }

    public async Task<Result<AuthResponse>> LoginWithEmailOtpAsync(EmailLoginRequest request)
    {
        var email = NormalizeEmail(request.Email);

        var verify = await _email.VerifyOtpAsync(email, request.Otp);
        if (!verify.Success)
        {
            _logger.LogWarning("Email OTP verification failed for {Email}: {Error}", email, verify.Error);
            return Result<AuthResponse>.Unauthorized(verify.Error ?? "Invalid OTP");
        }

        var user = await _userRepo.FirstOrDefaultAsync(u => u.Email == email);
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = $"email_{email}",
                Email = email,
                EmailVerified = true,
                // Phone is collected later during profile setup and verified via
                // WhatsApp; it stays "" (partial-index-filtered) until then.
                Phone = string.Empty,
                ReferralCode = GenerateReferralCode(),
                Role = UserRole.Customer
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("New user created via email OTP: {UserId} with email {Email}", user.Id, email);

            // Welcome money: ₹300 (admin: welcome_wallet_amount) in the wallet.
            await _wallet.GrantWelcomeCreditAsync(user.Id);

            // Welcome offer: one-time first-order coupon (acquisition incentive).
            // Reuses the existing coupon engine; values are config-driven so they
            // can be tuned without a code change. Loyalty coins are unaffected.
            var welcome = _config.GetSection("WelcomeOffer");
            if (welcome.GetValue("Enabled", true))
            {
                _context.Coupons.Add(new Coupon
                {
                    Id = Guid.NewGuid(),
                    UserId = user.Id,
                    Code = (welcome.GetValue("Code", "WELCOME150") ?? "WELCOME150")
                        .Trim().ToUpperInvariant(),
                    Type = RewardType.FlatDiscount,
                    Value = welcome.GetValue("FlatDiscount", 150m),
                    MinOrderAmount = welcome.GetValue("MinOrderAmount", 299m),
                    Source = "welcome",
                    IsUsed = false,
                    ExpiresAt = DateTime.UtcNow.AddDays(welcome.GetValue("ExpiryDays", 30)),
                    CreatedAt = DateTime.UtcNow,
                });
                await _context.SaveChangesAsync();
                _logger.LogInformation("Welcome coupon issued to new user {UserId}", user.Id);
            }
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        if (request.FcmToken != null)
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = DateTime.UtcNow;
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    /// <summary>
    /// Sends a login OTP to an operations-staff email (Rider / FacilityStaff).
    /// LOGIN-ONLY: unknown, customer, or deactivated emails all get the same
    /// generic rejection so this endpoint can't be used to probe which emails
    /// exist as customers.
    /// </summary>
    public async Task<Result<object>> SendStaffOtpAsync(SendEmailOtpRequest request)
    {
        var email = NormalizeEmail(request.Email);

        var staff = await _userRepo.FirstOrDefaultAsync(u =>
            u.Email == email
            && u.IsActive
            && (u.Role == UserRole.Rider || u.Role == UserRole.FacilityStaff || u.Role == UserRole.Operator));
        if (staff == null)
        {
            _logger.LogWarning("Staff OTP requested for non-staff email {Email}", email);
            return Result<object>.Unauthorized("Not registered. Contact your admin.");
        }

        var result = await _email.SendOtpAsync(email);
        if (!result.Success)
            return Result<object>.Failure(result.Error ?? "Failed to send OTP");
        return Result<object>.Success(new { message = "OTP sent" });
    }

    /// <summary>
    /// Verifies a staff email OTP and issues JWT + refresh token. Unlike the
    /// customer email flow, this NEVER creates a user — staff accounts are
    /// provisioned exclusively by an admin via /api/admin/staff.
    /// </summary>
    public async Task<Result<AuthResponse>> LoginStaffWithEmailOtpAsync(EmailLoginRequest request)
    {
        var email = NormalizeEmail(request.Email);

        var verify = await _email.VerifyOtpAsync(email, request.Otp);
        if (!verify.Success)
        {
            _logger.LogWarning("Staff email OTP verification failed for {Email}: {Error}", email, verify.Error);
            return Result<AuthResponse>.Unauthorized(verify.Error ?? "Invalid OTP");
        }

        var user = await _userRepo.FirstOrDefaultAsync(u =>
            u.Email == email
            && (u.Role == UserRole.Rider || u.Role == UserRole.FacilityStaff || u.Role == UserRole.Operator));
        if (user == null)
            return Result<AuthResponse>.Unauthorized("Not registered. Contact your admin.");

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        var needsUpdate = false;
        if (!user.EmailVerified)
        {
            user.EmailVerified = true;
            needsUpdate = true;
        }
        if (request.FcmToken != null)
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = DateTime.UtcNow;
            needsUpdate = true;
        }
        if (needsUpdate)
        {
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    // ── Staff phone + password (ops app) ──────────────────────────────────
    public const int StaffPasswordMinLength = 8;
    private const int MaxFailedLogins = 5;
    private static readonly TimeSpan LockoutFor = TimeSpan.FromMinutes(15);
    private const string WrongLogin = "Phone number or password is wrong.";
    // Verified against when the phone is unknown, so a miss takes as long as a
    // wrong password and the endpoint can't be used to find staff numbers.
    private static readonly string DummyHash = BCrypt.Net.BCrypt.HashPassword("pezvo-no-such-staff", 11);

    /// <summary>
    /// Registered staff only (Rider / FacilityStaff / Operator, active, with a
    /// password set by an admin). Never creates an account. 5 wrong tries lock
    /// the account for 15 minutes; an admin password reset unlocks it.
    /// </summary>
    public async Task<Result<AuthResponse>> LoginStaffWithPasswordAsync(StaffPasswordLoginRequest request)
    {
        var phone = NormalizeStaffPhone(request.Phone);
        var password = request.Password ?? string.Empty;
        if (phone == null || password.Length == 0 || password.Length > 128)
            return Result<AuthResponse>.Unauthorized(WrongLogin);

        // Older staff rows store the bare 10 digits (or 91XXXXXXXXXX); newer
        // ones store +91XXXXXXXXXX. Match any of them.
        var bare = phone[3..];
        var with91 = "91" + bare;
        var user = await _userRepo.FirstOrDefaultAsync(u =>
            (u.Phone == phone || u.Phone == bare || u.Phone == with91)
            && (u.Role == UserRole.Rider || u.Role == UserRole.FacilityStaff || u.Role == UserRole.Operator));

        if (user == null || string.IsNullOrEmpty(user.PasswordHash))
        {
            BCrypt.Net.BCrypt.Verify(password, DummyHash);
            _logger.LogWarning("Staff password login failed: no staff password for phone ending {Last4}", phone[^4..]);
            return Result<AuthResponse>.Unauthorized(WrongLogin);
        }

        var now = DateTime.UtcNow;
        if (user.LockedUntil.HasValue && user.LockedUntil.Value > now)
        {
            var mins = Math.Max(1, (int)Math.Ceiling((user.LockedUntil.Value - now).TotalMinutes));
            return Result<AuthResponse>.Forbidden($"Too many wrong tries. Try again in {mins} min or ask your admin to reset your password.");
        }

        if (!BCrypt.Net.BCrypt.Verify(password, user.PasswordHash))
        {
            user.FailedLoginCount++;
            if (user.FailedLoginCount >= MaxFailedLogins)
            {
                user.LockedUntil = now.Add(LockoutFor);
                user.FailedLoginCount = 0;
                _logger.LogWarning("Staff {UserId} locked after {Max} wrong passwords", user.Id, MaxFailedLogins);
            }
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
            return Result<AuthResponse>.Unauthorized(WrongLogin);
        }

        if (!user.IsActive || user.IsDeleted)
            return Result<AuthResponse>.Forbidden("Account is deactivated. Contact your admin.");

        user.FailedLoginCount = 0;
        user.LockedUntil = null;
        user.PhoneVerified = true;
        if (!string.IsNullOrWhiteSpace(request.FcmToken))
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = now;
        }
        _userRepo.Update(user);
        await _userRepo.SaveChangesAsync();

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);
        _logger.LogInformation("Staff {UserId} signed in with phone + password", user.Id);
        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile, user.MustChangePassword));
    }

    public async Task<Result<object>> ChangeStaffPasswordAsync(Guid userId, ChangePasswordRequest request)
    {
        var user = await _userRepo.FirstOrDefaultAsync(u => u.Id == userId
            && (u.Role == UserRole.Rider || u.Role == UserRole.FacilityStaff || u.Role == UserRole.Operator));
        if (user == null || string.IsNullOrEmpty(user.PasswordHash))
            return Result<object>.Failure("Password login isn't set up for this account.");
        if (!BCrypt.Net.BCrypt.Verify(request.CurrentPassword ?? string.Empty, user.PasswordHash))
            return Result<object>.Failure("Current password is wrong.");
        var error = StaffPasswordProblem(request.NewPassword);
        if (error != null) return Result<object>.Failure(error);
        if (request.NewPassword == request.CurrentPassword)
            return Result<object>.Failure("Choose a new password, different from the current one.");

        user.PasswordHash = BCrypt.Net.BCrypt.HashPassword(request.NewPassword, 11);
        user.MustChangePassword = false;
        user.PasswordChangedAt = DateTime.UtcNow;
        _userRepo.Update(user);
        await _userRepo.SaveChangesAsync();
        _logger.LogInformation("Staff {UserId} changed their password", user.Id);
        return Result<object>.Success(new { message = "Password changed" });
    }

    /// <summary>Null when acceptable, otherwise a message for the person.</summary>
    public static string? StaffPasswordProblem(string? password)
    {
        if (string.IsNullOrEmpty(password) || password.Length < StaffPasswordMinLength)
            return $"Password must be at least {StaffPasswordMinLength} characters.";
        if (password.Length > 128) return "Password is too long.";
        if (password.Trim().Length != password.Length) return "Password can't start or end with a space.";
        return null;
    }

    /// <summary>"+91XXXXXXXXXX" from any common way of typing an Indian mobile, else null.</summary>
    public static string? NormalizeStaffPhone(string? phone)
    {
        var digits = new string((phone ?? string.Empty).Where(char.IsDigit).ToArray());
        if (digits.Length == 11 && digits.StartsWith('0')) digits = digits[1..];
        if (digits.Length == 10) digits = "91" + digits;
        if (digits.Length != 12 || !digits.StartsWith("91") || digits[2] < '6') return null;
        return "+" + digits;
    }

    public async Task<Result<AuthResponse>> LoginWithGoogleAsync(GoogleLoginRequest request)
    {
        // Read the Google web client ID from the AppConfig DB table first (so it
        // can be set without a redeploy or a committed secret), falling back to
        // appsettings/env. Same pattern as ResendEmailOtpService.ResolveAsync.
        string? webClientId = null;
        try
        {
            webClientId = await _context.AppConfigs
                .Where(c => c.Key == "google_web_client_id" && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "AppConfig lookup for google_web_client_id failed; using config fallback");
        }
        if (string.IsNullOrWhiteSpace(webClientId))
            webClientId = _config["Google:WebClientId"];
        if (string.IsNullOrWhiteSpace(webClientId))
        {
            _logger.LogError("Google sign-in not configured: google_web_client_id / Google:WebClientId missing");
            return Result<AuthResponse>.Failure("Google sign-in not configured");
        }
        webClientId = webClientId.Trim();

        Google.Apis.Auth.GoogleJsonWebSignature.Payload payload;
        try
        {
            payload = await Google.Apis.Auth.GoogleJsonWebSignature.ValidateAsync(
                request.IdToken,
                new Google.Apis.Auth.GoogleJsonWebSignature.ValidationSettings
                {
                    Audience = new[] { webClientId }
                });
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Google token validation failed");
            return Result<AuthResponse>.Unauthorized("Invalid Google token");
        }

        var email = payload.Email?.Trim().ToLowerInvariant();
        if (string.IsNullOrEmpty(email))
            return Result<AuthResponse>.Unauthorized("Invalid Google token");
        var name = payload.Name;
        var picture = payload.Picture;

        var user = await _userRepo.FirstOrDefaultAsync(u => u.Email == email);
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = $"google_{payload.Subject}",
                Email = email,
                EmailVerified = true,
                Name = name,
                ProfilePhotoUrl = picture,
                // Phone is collected later during profile setup and verified via
                // WhatsApp; it stays "" (partial-index-filtered) until then.
                Phone = string.Empty,
                ReferralCode = GenerateReferralCode(),
                Role = UserRole.Customer
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("New user created via Google: {UserId} with email {Email}", user.Id, email);

            // Welcome money: ₹300 (admin: welcome_wallet_amount) in the wallet.
            await _wallet.GrantWelcomeCreditAsync(user.Id);

            // Welcome offer: one-time first-order coupon (acquisition incentive).
            // Reuses the existing coupon engine; values are config-driven so they
            // can be tuned without a code change. Loyalty coins are unaffected.
            var welcome = _config.GetSection("WelcomeOffer");
            if (welcome.GetValue("Enabled", true))
            {
                _context.Coupons.Add(new Coupon
                {
                    Id = Guid.NewGuid(),
                    UserId = user.Id,
                    Code = (welcome.GetValue("Code", "WELCOME150") ?? "WELCOME150")
                        .Trim().ToUpperInvariant(),
                    Type = RewardType.FlatDiscount,
                    Value = welcome.GetValue("FlatDiscount", 150m),
                    MinOrderAmount = welcome.GetValue("MinOrderAmount", 299m),
                    Source = "welcome",
                    IsUsed = false,
                    ExpiresAt = DateTime.UtcNow.AddDays(welcome.GetValue("ExpiryDays", 30)),
                    CreatedAt = DateTime.UtcNow,
                });
                await _context.SaveChangesAsync();
                _logger.LogInformation("Welcome coupon issued to new user {UserId}", user.Id);
            }
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        var needsUpdate = false;
        if (!string.IsNullOrEmpty(name) && string.IsNullOrEmpty(user.Name))
        {
            user.Name = name;
            needsUpdate = true;
        }
        if (!string.IsNullOrEmpty(picture) && string.IsNullOrEmpty(user.ProfilePhotoUrl))
        {
            user.ProfilePhotoUrl = picture;
            needsUpdate = true;
        }
        if (request.FcmToken != null)
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = DateTime.UtcNow;
            needsUpdate = true;
        }
        if (needsUpdate)
        {
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    public async Task<Result<AuthResponse>> LoginWithAppleAsync(AppleLoginRequest request)
    {
        // Expected audience is the iOS bundle id. Read from the AppConfig DB table
        // first (so it can be changed without a redeploy), then appsettings/env,
        // then a literal fallback. Same pattern as the Google sign-in flow.
        string? bundleId = null;
        try
        {
            bundleId = await _context.AppConfigs
                .Where(c => c.Key == "apple_bundle_id" && c.IsActive)
                .Select(c => c.Value)
                .FirstOrDefaultAsync();
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "AppConfig lookup for apple_bundle_id failed; using config fallback");
        }
        if (string.IsNullOrWhiteSpace(bundleId))
            bundleId = _config["Apple:BundleId"];
        if (string.IsNullOrWhiteSpace(bundleId))
            bundleId = "com.pezvo.customer";
        bundleId = bundleId.Trim();

        // Fetch Apple's public signing keys (JWKS), cached ~1h to avoid a network
        // round-trip on every sign-in.
        string? jwksJson = _cache.Get<string>("apple_jwks");
        if (string.IsNullOrEmpty(jwksJson))
        {
            try
            {
                jwksJson = await _http.GetStringAsync("https://appleid.apple.com/auth/keys");
                _cache.Set("apple_jwks", jwksJson, TimeSpan.FromHours(1));
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Failed to fetch Apple JWKS");
                return Result<AuthResponse>.Unauthorized("Invalid Apple token");
            }
        }

        System.Security.Claims.ClaimsPrincipal principal;
        try
        {
            var jwks = new JsonWebKeySet(jwksJson);
            // Keep Apple's claim names as they are ("email", "sub"). By default
            // the handler renames them to long XML-schema names, so reading
            // "email" below found nothing and every Apple sign-in was refused.
            var handler = new JwtSecurityTokenHandler { MapInboundClaims = false };
            principal = handler.ValidateToken(
                request.IdentityToken,
                new TokenValidationParameters
                {
                    ValidIssuer = "https://appleid.apple.com",
                    ValidateIssuer = true,
                    ValidAudience = bundleId,
                    ValidateAudience = true,
                    IssuerSigningKeys = jwks.GetSigningKeys(),
                    ValidateIssuerSigningKey = true,
                    ValidateLifetime = true
                },
                out _);
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Apple token validation failed");
            return Result<AuthResponse>.Unauthorized("Invalid Apple token");
        }

        var email = principal.FindFirst("email")?.Value?.Trim().ToLowerInvariant();
        var sub = principal.FindFirst("sub")?.Value;
        if (string.IsNullOrEmpty(email))
            return Result<AuthResponse>.Unauthorized("Apple account has no email");

        // Apple shares the name with the app, not in the token. Use it so the
        // customer is never asked again for what Apple already gave us.
        var appleName = string.Join(' ', new[] { request.GivenName, request.FamilyName }
            .Select(n => n?.Trim()).Where(n => !string.IsNullOrEmpty(n)));
        if (appleName.Length > 100) appleName = appleName[..100];

        var user = await _userRepo.FirstOrDefaultAsync(u => u.Email == email);
        if (user != null && string.IsNullOrWhiteSpace(user.Name) && appleName.Length > 0)
        {
            user.Name = appleName;
            await _userRepo.SaveChangesAsync();
        }
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                Name = appleName.Length > 0 ? appleName : null,
                FirebaseUid = $"apple_{sub}",
                Email = email,
                EmailVerified = true,
                // Phone is collected later during profile setup and verified via
                // WhatsApp; it stays "" (partial-index-filtered) until then.
                Phone = string.Empty,
                ReferralCode = GenerateReferralCode(),
                Role = UserRole.Customer
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("New user created via Apple: {UserId} with email {Email}", user.Id, email);

            // Welcome money: ₹300 (admin: welcome_wallet_amount) in the wallet.
            await _wallet.GrantWelcomeCreditAsync(user.Id);

            // Welcome offer: one-time first-order coupon (acquisition incentive).
            // Reuses the existing coupon engine; values are config-driven so they
            // can be tuned without a code change. Loyalty coins are unaffected.
            var welcome = _config.GetSection("WelcomeOffer");
            if (welcome.GetValue("Enabled", true))
            {
                _context.Coupons.Add(new Coupon
                {
                    Id = Guid.NewGuid(),
                    UserId = user.Id,
                    Code = (welcome.GetValue("Code", "WELCOME150") ?? "WELCOME150")
                        .Trim().ToUpperInvariant(),
                    Type = RewardType.FlatDiscount,
                    Value = welcome.GetValue("FlatDiscount", 150m),
                    MinOrderAmount = welcome.GetValue("MinOrderAmount", 299m),
                    Source = "welcome",
                    IsUsed = false,
                    ExpiresAt = DateTime.UtcNow.AddDays(welcome.GetValue("ExpiryDays", 30)),
                    CreatedAt = DateTime.UtcNow,
                });
                await _context.SaveChangesAsync();
                _logger.LogInformation("Welcome coupon issued to new user {UserId}", user.Id);
            }
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        if (request.FcmToken != null)
        {
            user.FcmToken = request.FcmToken;
            user.FcmTokenUpdatedAt = DateTime.UtcNow;
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        var accessToken = GenerateJwt(user);
        var refreshToken = await CreateRefreshTokenAsync(user.Id);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    public async Task<Result<AuthResponse>> LoginAsAdminAsync(AdminLoginRequest request)
    {
        var expectedUser = _config["AdminAuth:Username"];
        var expectedPass = _config["AdminAuth:Password"];

        // Admin access is by approved email + OTP only. The shared password
        // login stays off unless explicitly enabled (AdminAuth:PasswordLoginEnabled).
        if (!_config.GetValue<bool>("AdminAuth:PasswordLoginEnabled", false))
            return Result<AuthResponse>.Unauthorized("Password login is disabled. Use your approved email.");

        if (string.IsNullOrEmpty(expectedUser) || string.IsNullOrEmpty(expectedPass)
            || expectedPass.StartsWith("SET_VIA_ENV"))
            return Result<AuthResponse>.Failure("Admin auth is not configured");

        if (!string.Equals(request.Username, expectedUser, StringComparison.Ordinal)
            || !string.Equals(request.Password, expectedPass, StringComparison.Ordinal))
            return Result<AuthResponse>.Unauthorized("Invalid username or password");

        const string adminFirebaseUid = "admin_builtin";
        var user = await _userRepo.FirstOrDefaultAsync(u => u.FirebaseUid == adminFirebaseUid);
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = adminFirebaseUid,
                // Admins sign in by email and have no phone. Leave it empty so
                // the partial unique index on Phone ("Phone" <> '') doesn't
                // collide when more than one admin exists.
                Phone = "",
                Name = "Admin",
                Role = UserRole.Admin,
                ReferralCode = GenerateReferralCode(),
                IsActive = true
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("Built-in admin user created: {UserId}", user.Id);
        }
        else if (user.Role != UserRole.Admin)
        {
            user.Role = UserRole.Admin;
            _userRepo.Update(user);
            await _userRepo.SaveChangesAsync();
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Admin account is deactivated");

        // Break-glass password admin → full access (wildcard permission).
        var accessToken = GenerateJwt(user, "Admin", new[] { "*" });
        var refreshToken = await CreateRefreshTokenAsync(user.Id, adminSession: true);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            user.Role.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    // ── Admin email-OTP login (allowlisted) ─────────────────────────────────
    // Only emails in AdminAuth:AllowedEmails (comma-separated) may sign in as
    // admin. To add people, extend that config value. This replaces the shared
    // username/password as the primary admin login.

    public async Task<Result<object>> SendAdminOtpAsync(SendEmailOtpRequest request)
    {
        var email = NormalizeEmail(request.Email);
        if (!_rbac.IsAllowedEmail(email))
        {
            _logger.LogWarning("Admin OTP requested for non-allowlisted email {Email}", email);
            // Don't reveal whether an email is allowlisted.
            return Result<object>.Unauthorized("This email is not authorised for admin access.");
        }

        var result = await _email.SendOtpAsync(email);
        if (!result.Success)
            return Result<object>.Failure(result.Error ?? "Failed to send OTP");
        return Result<object>.Success(new { message = "OTP sent" });
    }

    public async Task<Result<AuthResponse>> LoginAdminWithEmailOtpAsync(EmailLoginRequest request)
    {
        var email = NormalizeEmail(request.Email);
        var roleName = _rbac.RoleForEmail(email);
        if (roleName == null)
            return Result<AuthResponse>.Unauthorized("This email is not authorised for admin access.");

        var verify = await _email.VerifyOtpAsync(email, request.Otp);
        if (!verify.Success)
        {
            _logger.LogWarning("Admin email OTP verification failed for {Email}: {Error}", email, verify.Error);
            return Result<AuthResponse>.Unauthorized(verify.Error ?? "Invalid OTP");
        }

        var perms = await _rbac.PermissionsForRoleAsync(roleName);

        // Find (or promote/create) the admin-panel user for this email.
        var user = await _userRepo.FirstOrDefaultAsync(u => u.Email == email);
        if (user == null)
        {
            user = new User
            {
                Id = Guid.NewGuid(),
                FirebaseUid = $"admin_{Guid.NewGuid():N}",
                // Empty (not "+ADMIN") so multiple email admins don't collide on
                // the partial unique Phone index ("Phone" <> '').
                Phone = "",
                Name = roleName,
                Email = email,
                EmailVerified = true,
                Role = UserRole.Admin,
                ReferralCode = GenerateReferralCode(),
                IsActive = true,
            };
            await _userRepo.AddAsync(user);
            await _userRepo.SaveChangesAsync();
            _logger.LogInformation("Admin-panel user created for {Email} with role {Role}", email, roleName);
        }
        else
        {
            // The same person can also be a customer (same email in the app).
            // Admin rights come from this session's token, never from changing
            // their account: a customer stays a Customer. Accounts promoted by
            // the old behaviour (customer sign-ups, not admin_* accounts) are
            // put back to Customer.
            var changed = false;
            if (user.Role == UserRole.Admin && !user.FirebaseUid.StartsWith("admin_"))
            { user.Role = UserRole.Customer; changed = true; }
            if (!user.EmailVerified) { user.EmailVerified = true; changed = true; }
            if (changed)
            {
                _userRepo.Update(user);
                await _userRepo.SaveChangesAsync();
            }
        }

        if (!user.IsActive)
            return Result<AuthResponse>.Forbidden("Admin account is deactivated");

        var accessToken = GenerateJwt(user, roleName, perms);
        var refreshToken = await CreateRefreshTokenAsync(user.Id, adminSession: true);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            UserRole.Admin.ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(accessToken, refreshToken, profile));
    }

    public async Task<Result<AuthResponse>> RefreshTokenAsync(string refreshToken)
    {
        var tokenHash = HashToken(refreshToken);
        var storedToken = await _context.RefreshTokens
            .Include(t => t.User)
            .FirstOrDefaultAsync(t => t.TokenHash == tokenHash && !t.IsRevoked);

        if (storedToken == null)
            return Result<AuthResponse>.Unauthorized("Invalid refresh token");

        if (storedToken.ExpiresAt < DateTime.UtcNow)
        {
            storedToken.IsRevoked = true;
            await _context.SaveChangesAsync();
            return Result<AuthResponse>.Unauthorized("Refresh token expired");
        }

        var user = storedToken.User;
        if (!user.IsActive || user.IsDeleted)
            return Result<AuthResponse>.Forbidden("Account is deactivated");

        storedToken.IsRevoked = true;

        // Re-emit admin-panel permissions on refresh so RBAC survives a token
        // refresh. Resolve the current role from the email allowlist (picks up
        // permission edits); a built-in/password admin with no mapped email
        // keeps full access.
        string? adminRole = null;
        IEnumerable<string>? adminPerms = null;
        var adminSession = storedToken.IsAdminSession || user.Role == UserRole.Admin;
        if (user.Role == UserRole.Admin)
        {
            adminRole = user.Email != null ? _rbac.RoleForEmail(user.Email) : null;
            if (adminRole != null)
                adminPerms = await _rbac.PermissionsForRoleAsync(adminRole);
            else { adminRole = "Admin"; adminPerms = new[] { "*" }; }
        }
        else if (storedToken.IsAdminSession)
        {
            // Customer who also has admin access: only while still approved.
            adminRole = user.Email != null ? _rbac.RoleForEmail(user.Email) : null;
            if (adminRole != null)
                adminPerms = await _rbac.PermissionsForRoleAsync(adminRole);
            else
                return Result<AuthResponse>.Unauthorized("This email is no longer authorised for admin access.");
        }

        var newAccessToken = GenerateJwt(user, adminRole, adminPerms);
        var newRefreshToken = await CreateRefreshTokenAsync(user.Id, adminSession);
        var profile = new UserProfileDto(user.Id, user.Phone, user.Name, user.Email,
            (adminSession ? UserRole.Admin : user.Role).ToString(), user.IsStudentVerified, user.ReferralCode,
            user.CoinBalance, user.ProfilePhotoUrl, user.Gender, user.DateOfBirth,
            user.AcceptedTermsVersion);

        return Result<AuthResponse>.Success(new AuthResponse(newAccessToken, newRefreshToken, profile));
    }

    private static string NormalizePhone(string phone)
    {
        var digits = new string(phone.Where(char.IsDigit).ToArray());
        if (digits.Length == 10) digits = "91" + digits;
        return "+" + digits;
    }

    private static string NormalizeEmail(string email) => (email ?? string.Empty).Trim().ToLowerInvariant();

    private async Task<string> CreateRefreshTokenAsync(Guid userId, bool adminSession = false)
    {
        var refreshExpiryDays = _config.GetValue<int>("JwtSettings:RefreshExpiryInDays", 30);
        var rawToken = GenerateRefreshToken();

        var token = new RefreshToken
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            // Only the hash is stored: a database leak must not hand out
            // working sessions. Lookups use TokenHash.
            Token = string.Empty,
            TokenHash = HashToken(rawToken),
            ExpiresAt = DateTime.UtcNow.AddDays(refreshExpiryDays),
            IsAdminSession = adminSession,
        };

        _context.RefreshTokens.Add(token);
        await _context.SaveChangesAsync();
        return rawToken;
    }

    private static string HashToken(string token)
    {
        var hash = SHA256.HashData(Encoding.UTF8.GetBytes(token));
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    private string GenerateJwt(User user, string? adminRole = null,
        IEnumerable<string>? adminPerms = null)
    {
        var jwtSettings = _config.GetSection("JwtSettings");
        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtSettings["Secret"]!));
        var credentials = new SigningCredentials(key, SecurityAlgorithms.HmacSha256);

        var claims = new List<Claim>
        {
            new Claim(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new Claim(ClaimTypes.MobilePhone, user.Phone),
            new Claim(ClaimTypes.Role, user.Role.ToString()),
            new Claim("firebase_uid", user.FirebaseUid)
        };

        // Admin-panel RBAC: carry the role name + one "perm" claim per granted
        // permission key. The admin API enforces these centrally (see
        // AdminEndpoints permission filter). Admins get the wildcard "*".
        if (adminRole != null)
        {
            claims.Add(new Claim("admin_role", adminRole));
            if (user.Role != UserRole.Admin)
                claims.Add(new Claim(ClaimTypes.Role, UserRole.Admin.ToString()));
        }
        if (adminPerms != null)
            foreach (var p in adminPerms)
                claims.Add(new Claim("perm", p));

        // Solo Operator: one person doing BOTH the rider and facility jobs.
        // We keep their primary role claim ("Operator", from user.Role above —
        // so /api/users/me still reports Operator) and ADDITIONALLY grant the
        // "Rider" and "FacilityStaff" role claims. ASP.NET RequireRole/IsInRole
        // succeed if ANY role claim matches, so an Operator token satisfies the
        // RiderOnly and FacilityStaffOnly policies (and the IsInRole("Rider")
        // guard) with NO change to any policy definition. Customers never get
        // these claims.
        if (user.Role == UserRole.Operator)
        {
            claims.Add(new Claim(ClaimTypes.Role, "Rider"));
            claims.Add(new Claim(ClaimTypes.Role, "FacilityStaff"));
        }

        var token = new JwtSecurityToken(
            issuer: jwtSettings["Issuer"],
            audience: jwtSettings["Audience"],
            claims: claims,
            // Short-lived: the apps renew silently with the refresh token, so a
            // removed permission or a stolen token stops working quickly. The
            // admin portal has no silent renew, so its session is a work day.
            // Staff stay at a day for now: the ops app puts the token in its
            // live-alarm socket URL once, so a short token would silently stop
            // reconnects (lower it once the app renews the socket token).
            expires: DateTime.UtcNow.AddMinutes(adminRole != null
                ? _config.GetValue<double>("JwtSettings:AdminExpiryInMinutes", 480)
                : user.Role is UserRole.Rider or UserRole.FacilityStaff or UserRole.Operator
                    ? _config.GetValue<double>("JwtSettings:StaffExpiryInMinutes", 1440)
                    : double.Parse(jwtSettings["ExpiryInMinutes"]!)),
            signingCredentials: credentials);

        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    private static string GenerateRefreshToken()
    {
        var bytes = RandomNumberGenerator.GetBytes(64);
        return Convert.ToBase64String(bytes);
    }

    private static string GenerateReferralCode()
    {
        const string chars = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        var bytes = RandomNumberGenerator.GetBytes(8);
        return new string(bytes.Select(b => chars[b % chars.Length]).ToArray());
    }
}

/// <summary>Mutable counter kept in the memory cache (OTP limits).</summary>
internal sealed class OtpCounter { public int Value; }
