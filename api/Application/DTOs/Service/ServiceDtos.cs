namespace Pezvo.API.Application.DTOs.Service;

// GET /api/services. The first ten fields are unchanged since app 1.0 (old
// builds read only those); everything after them is additive and optional.
public record ServiceDto(
    Guid Id, string Name, string? Description, string Category,
    decimal PricePerPiece, string? IconUrl, string? Emoji, int SortOrder,
    List<GarmentTypeDto> GarmentTypes,
    // Older free-form options only (bags / shoes). Care levels are NOT listed
    // here, so old builds never show or send them.
    List<ServiceTreatmentDto> Treatments,
    // Customer-facing name ("Ironing (Steam Press)"); null = use Name.
    string? DisplayName = null,
    // True when the service is sold in care levels (see CareLevels).
    bool CareLevelsEnabled = false,
    // Regular / Premium / Premium Express, in display order. Empty when off.
    List<CareLevelDto>? CareLevels = null,
    // How level badges are drawn: "ribbon" | "label" | "none".
    string BadgeStyle = "ribbon",
    // Live price offers (Admin → Price offers). Added per request, never
    // cached, so an ended offer disappears when the bill stops charging it.
    List<Pezvo.API.Application.Services.PriceOffers.PriceOfferDto>? Offers = null);

// CarePrices: price of this item per care level code ("regular" → 15, …),
// already rounded and with admin overrides applied. Null when the service has
// no care levels; PriceOverride stays the plain (legacy) price.
public record GarmentTypeDto(Guid Id, string Name, string? Emoji, decimal? PriceOverride, int SortOrder,
    Dictionary<string, decimal>? CarePrices = null);

public record ServiceTreatmentDto(Guid Id, string Name, string? Description, decimal PriceMultiplier, int SortOrder);

/// <summary>One care level of a service, everything the apps need to show and book it.</summary>
public record CareLevelDto(
    Guid Id,
    string Code,                 // "regular" | "premium" | "express" — send this when booking
    string Name,                 // "Premium Express"
    string? Benefits,            // "Steam press, crisp collar & cuffs, …"
    decimal PriceMultiplier,     // × the plain item price (before rounding / overrides)
    int? TurnaroundHours,        // promised turnaround, e.g. 48 / 24
    decimal CoinMultiplier,      // cashback multiplier on delivery, e.g. 2 = double cashback (name kept for old apps)
    bool IsDefault,              // pre-selected level
    string? BadgeText,           // "Most chosen"; null = no badge
    int SortOrder,
    decimal PricePerPiece,       // the service's per-piece rate at this level
    decimal FromPrice,           // cheapest item at this level ("from ₹X")
    // What the level includes (✓) and doesn't (✗), in display order.
    List<CareLevelFeatureDto>? Features = null,
    // Optional before/after picture for the compare sheet.
    string? ImageUrl = null);

/// <summary>One line of a care level's ticks and crosses.</summary>
public record CareLevelFeatureDto(string Label, bool Included);
