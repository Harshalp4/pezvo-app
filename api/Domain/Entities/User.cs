namespace Pezvo.API.Domain.Entities;

using Pezvo.API.Domain.Enums;

public class User
{
    public Guid Id { get; set; }
    public string FirebaseUid { get; set; } = string.Empty;
    public string Phone { get; set; } = string.Empty;
    public string? Name { get; set; }
    public string? Email { get; set; }
    public bool EmailVerified { get; set; }
    public bool PhoneVerified { get; set; }
    /// <summary>
    /// Enable/disable switch. When false the account is blocked from logging in
    /// via every path (OTP, Google, Apple) — the login guards return Forbidden.
    /// </summary>
    public bool IsActive { get; set; } = true;

    /// <summary>
    /// Soft delete. Kept in the DB for records/orders history but treated as
    /// gone: also forced IsActive=false so login is blocked. Reversible (restore).
    /// </summary>
    public bool IsDeleted { get; set; } = false;
    public DateTime? DeletedAt { get; set; }

    /// <summary>Staff test account used as a customer: every order it places is a test order.</summary>
    public bool IsTestCustomer { get; set; }

    public bool IsStudentVerified { get; set; }
    public string ReferralCode { get; set; } = string.Empty;
    public UserRole Role { get; set; } = UserRole.Customer;

    // ── Staff phone + password login (ops app). Customers never get one. ──
    /// <summary>BCrypt hash. Null = no password login for this account.</summary>
    public string? PasswordHash { get; set; }
    /// <summary>Set by an admin (temporary password); the ops app asks for a new one first.</summary>
    public bool MustChangePassword { get; set; }
    public int FailedLoginCount { get; set; }
    public DateTime? LockedUntil { get; set; }
    public DateTime? PasswordChangedAt { get; set; }
    public int CoinBalance { get; set; }
    /// <summary>Rewards wallet balance (₹). Mirrors the sum of WalletTransactions.</summary>
    public decimal WalletBalance { get; set; }
    public string? FcmToken { get; set; }
    public DateTime? FcmTokenUpdatedAt { get; set; }
    public string? ProfilePhotoUrl { get; set; }
    public string? Gender { get; set; }
    public DateOnly? DateOfBirth { get; set; }

    // ── Acquisition attribution (first-touch) ────────────────────────────────
    /// <summary>
    /// The promo code the user was FIRST acquired through (e.g. an influencer
    /// code). Set once, on the first order that redeems a code, and never
    /// overwritten — so the influencer keeps credit for all their repeat
    /// business. Null for organically-acquired users.
    /// </summary>
    public string? AcquisitionSourceCode { get; set; }

    /// <summary>Denormalised source label at acquisition time (e.g. "Influencer – Riya").</summary>
    public string? AcquisitionSourceName { get; set; }

    /// <summary>When the acquisition code was first redeemed.</summary>
    public DateTime? AcquisitionAt { get; set; }

    // ── Install attribution (tracked links / QR codes) ───────────────────────
    /// <summary>Channel the app install came from (Play referrer or likely iOS click match).</summary>
    public Guid? InstallChannelId { get; set; }
    public string? InstallUtmSource { get; set; }
    public string? InstallUtmCampaign { get; set; }
    public string? InstallUtmMedium { get; set; }
    /// <summary>Android Play install referrer as received (max 500 chars).</summary>
    public string? InstallReferrerRaw { get; set; }
    /// <summary>"referrer" (exact, Android) | "likely" (iOS click within 48h, same network) | null.</summary>
    public string? InstallMatch { get; set; }
    /// <summary>When the app reported the install signals (set once).</summary>
    public DateTime? InstallAt { get; set; }

    // ── "How did you hear about Pezvo?" (self-reported, optional) ────────────
    public string? HeardFrom { get; set; }
    public string? HeardFromDetail { get; set; }
    /// <summary>Salesperson channel the customer picked, if any.</summary>
    public Guid? HeardFromChannelId { get; set; }
    /// <summary>Answered or skipped — the question is only asked once.</summary>
    public DateTime? HeardFromAskedAt { get; set; }

    // ── Final marketing attribution (AcquisitionAttributionPolicy) ───────────
    public Guid? AttributedChannelId { get; set; }
    /// <summary>"promo_code" | "referral" | "install_link" | "likely_click" | "self_reported" | "unknown".</summary>
    public string? AttributionMethod { get; set; }

    /// <summary>
    /// Last time the welcome/celebration popup was shown to this user. Drives the
    /// "once ever / once a day" frequency so it isn't shown more than configured.
    /// </summary>
    public DateTime? WelcomePopupSeenAt { get; set; }

    /// <summary>
    /// The version of the Care &amp; Service Terms this user last accepted. When it
    /// differs from the current live version the app re-prompts with a blocking
    /// checkbox at checkout (first-time + on-version-change model).
    /// </summary>
    public string? AcceptedTermsVersion { get; set; }
    public DateTime? AcceptedTermsAt { get; set; }

    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;

    public ICollection<Address> Addresses { get; set; } = new List<Address>();
    public ICollection<Order> Orders { get; set; } = new List<Order>();
    public Rider? Rider { get; set; }
    public ICollection<CoinsLedger> CoinsLedgers { get; set; } = new List<CoinsLedger>();
    public ICollection<Notification> Notifications { get; set; } = new List<Notification>();
}
