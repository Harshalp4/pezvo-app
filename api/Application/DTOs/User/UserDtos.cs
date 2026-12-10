namespace Pezvo.API.Application.DTOs.User;

public record UpdateProfileRequest(
    string? Name,
    string? Email,
    string? ProfilePhotoUrl,
    string? Phone = null,
    string? Gender = null,
    DateOnly? DateOfBirth = null);

public record AddressDto(
    Guid Id, string Label, string AddressLine1, string? AddressLine2,
    string City, string Pincode, double Lat, double Lng, bool IsDefault,
    string? FlatNumber = null, string? Wing = null, string? BuildingName = null,
    string? FullLine1 = null);

public record CreateAddressRequest(
    string Label, string AddressLine1, string? AddressLine2,
    string City, string Pincode, double Lat, double Lng, bool IsDefault,
    string? FlatNumber = null, string? Wing = null, string? BuildingName = null,
    // The apps send the pin as latitude/longitude; accept both spellings.
    double? Latitude = null, double? Longitude = null);

public record UpdateAddressRequest(
    string? Label, string? AddressLine1, string? AddressLine2,
    string? City, string? Pincode, double? Lat, double? Lng,
    string? FlatNumber = null, string? Wing = null, string? BuildingName = null,
    double? Latitude = null, double? Longitude = null);

public record SavingsDto(
    decimal TotalSaved,
    decimal CoinSavings,
    decimal StudentSavings,
    decimal AdminSavings,
    // Count of delivered orders — surfaced on the home savings strip
    // ("You've saved ₹X with Pezvo · N orders") so the customer can see
    // their lifetime order count alongside their savings.
    int OrderCount);

public record StudentVerifyRequest(string IdPhotoUrl);

/// <summary>Status: "None" (never applied), "Pending", "Approved" or "Rejected"
/// (latest request). IsVerified is what pricing uses.</summary>
public record StudentVerificationStatusDto(bool IsVerified, string Status, string? ReviewNote, DateTime? SubmittedAt);
