namespace Pezvo.API.Application.DTOs.Lead;

/// <summary>
/// Public callback request from the marketing website.
/// <paramref name="Hp"/> is a honeypot: the form renders it off-screen, so a
/// human never fills it. Any non-empty value is treated as a bot.
/// </summary>
public record CreateLeadRequest(
    string Name,
    string Phone,
    string? Pincode,
    string? Area,
    string? Service,
    string? PreferredSlot,
    string? Notes,
    string? Source,
    string? Utm,
    string? Hp);

/// <summary>
/// Callback request from inside the signed-in app (app-open ping or the Bubbles
/// "call me back" button). Name/phone come from the authenticated user, so the
/// body only carries the source and optional notes.
/// </summary>
public record AppCallbackRequest(string? Source, string? Notes, string? Utm = null);

public record AppInstallRequest(Guid InstallationId, string? Utm);

public record LeadDto(
    Guid Id,
    string Name,
    string Phone,
    string? Pincode,
    string? Area,
    string? Service,
    string? PreferredSlot,
    string? Notes,
    string? Source,
    string? Utm,
    string Status,
    DateTime CreatedAt);
