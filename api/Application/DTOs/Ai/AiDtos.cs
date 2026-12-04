namespace Pezvo.API.Application.DTOs.Ai;

// ── Phase 1: Book with AI (text) ─────────────────────────────────────────────

/// <summary>Incoming: the customer's natural-language booking sentence.</summary>
public record ParseBookingRequest(
    string Text,
    string? Timezone,
    List<string>? AddressLabels);

/// <summary>
/// Raw structured intent the model returns (before we resolve it to real IDs).
/// Deliberately loose strings — the endpoint validates + resolves against the
/// live catalog and slots, so the model never sees our IDs and can't hallucinate one.
/// </summary>
public record AiBookingIntent(
    bool Understood,
    string? Service,   // "dry_clean" | "wash_iron" | "wash_fold" | null
    string? Day,       // "today" | "tomorrow" | "YYYY-MM-DD" | null
    string? Part,      // "morning" | "afternoon" | "evening" | null
    string? Address,   // a saved label the model matched, or null
    string Urgency,    // "normal" | "express"
    double Confidence,
    string Reply,
    List<AiGarment>? Items = null); // garments the customer named with counts

/// <summary>Outgoing: a ready-to-confirm booking resolved to real IDs.</summary>
public record ParseBookingResponse(
    bool Understood,
    string Reply,
    ResolvedBooking? Booking);

public record ResolvedBooking(
    Guid? ServiceId,
    string? ServiceName,
    string? ServiceEmoji,
    Guid? SlotId,
    DateOnly? Date,
    string? SlotLabel,
    string? AddressLabel,
    string Urgency,
    double Confidence,
    List<AiGarment>? Items = null); // {name,count} the customer mentioned

// ── Phase 3/4: Vision (photo → order, care-label / stain advisor) ────────────

/// <summary>
/// Incoming vision request. Mode "count" → identify garments; mode "care" →
/// read a care label / diagnose a stain and advise a safe service.
/// </summary>
public record ParseImageRequest(
    string ImageBase64,
    string? MediaType, // "image/jpeg" (default) | "image/png"
    string? Mode);     // "count" | "care"

public record AiGarment(string Name, int Count, string? Service);

public record ParseImageResponse(
    string Kind,               // "count" | "care"
    List<AiGarment>? Items,    // populated for count mode
    string? Advice,            // populated for care mode
    string Reply);
