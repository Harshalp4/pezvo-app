namespace Pezvo.API.Application.Services;

using System.Security.Cryptography;

/// <summary>Gift card code generation + normalisation ("PZGC-XXXX-XXXX").</summary>
public static class GiftCardCodes
{
    // No 0/O, 1/I/L — easy to read off a card or a WhatsApp message.
    private const string Alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

    public static string Generate()
    {
        Span<char> part = stackalloc char[8];
        for (var i = 0; i < part.Length; i++)
            part[i] = Alphabet[RandomNumberGenerator.GetInt32(Alphabet.Length)];
        return $"PZGC-{part[..4]}-{part[4..]}";
    }

    /// <summary>
    /// Uppercases and trims; accepts the code with or without dashes/spaces.
    /// Returns null when it can't be a gift card code at all.
    /// </summary>
    public static string? Normalize(string? input)
    {
        if (string.IsNullOrWhiteSpace(input)) return null;
        var raw = new string(input.Where(char.IsLetterOrDigit).ToArray()).ToUpperInvariant();
        if (raw.Length != 12 || !raw.StartsWith("PZGC")) return null;
        return $"PZGC-{raw[4..8]}-{raw[8..]}";
    }
}
