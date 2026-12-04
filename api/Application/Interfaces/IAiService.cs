namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Ai;

/// <summary>
/// Server-side wrapper around the Anthropic Messages API. The API key lives only
/// here (read from the AppConfig `secret_anthropic_api_key` row, never exposed to
/// the apps). Text intent uses Claude Haiku 4.5 (cheap, fast, structured output);
/// vision uses Claude Opus 5.
/// </summary>
public interface IAiService
{
    /// <summary>True when the feature is switched on AND a key is configured.</summary>
    Task<bool> IsEnabledAsync(CancellationToken ct = default);

    /// <summary>Parse a natural-language booking sentence into structured intent.</summary>
    Task<AiBookingIntent> ParseBookingAsync(
        string text, IReadOnlyList<string> addressLabels, CancellationToken ct = default);

    /// <summary>Identify garments in a photo, or read a care label / diagnose a stain.</summary>
    Task<ParseImageResponse> ParseImageAsync(
        byte[] image, string mediaType, string mode, CancellationToken ct = default);
}
