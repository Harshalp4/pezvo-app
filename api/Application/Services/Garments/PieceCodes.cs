namespace Pezvo.API.Application.Services.Garments;

using System.Security.Cryptography;
using System.Text.RegularExpressions;

public enum ScanKind { Piece, Order, Unsupported, Invalid }

/// <summary>What a scanned or typed code points at, before any DB lookup.</summary>
public sealed record ScanTarget(ScanKind Kind, Guid? PieceId = null, string? PieceCode = null,
    string? OrderNumber = null, string? Message = null, Guid? OrderId = null)
{
    /// <summary>The order bag label QR (pezvo:v1:order:&lt;id&gt;), not a typed order number.</summary>
    public bool IsBagLabel => Kind == ScanKind.Order && OrderId != null;
}

/// <summary>
/// Tag identifiers.
///   Machine payload (QR):  pezvo:v1:piece:&lt;32 hex&gt;   — type + opaque id only.
///   Order bag label (QR):  pezvo:v1:order:&lt;32 hex&gt;   — the bag, not a garment.
///   Human code (printed):  G-7KQ2MX                    — 6 chars, no 0/O/1/I.
///                          (tags made before Dec 2026 have 5: G-7KQ2M; both scan.)
/// Neither carries customer data or processing status, so the same tag stays
/// valid for the whole journey. Knowing a code grants nothing: every lookup
/// goes through the authenticated facility API.
/// Reserved types for later: bag, batch, package, location.
/// </summary>
public static partial class PieceCodes
{
    public const string Prefix = "pezvo";
    public const string Version = "v1";
    private const string Alphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
    private static readonly HashSet<string> ReservedTypes = new(StringComparer.OrdinalIgnoreCase)
        { "bag", "batch", "package", "location" };

    /// <summary>Length of NEW codes. 32^6 ≈ 1.07 billion, so random clashes
    /// stay negligible for years; older 5-char codes remain valid.</summary>
    public const int NewCodeLength = 6;

    public static string NewPieceCode()
    {
        Span<char> c = stackalloc char[NewCodeLength];
        for (var i = 0; i < c.Length; i++) c[i] = Alphabet[RandomNumberGenerator.GetInt32(Alphabet.Length)];
        return "G-" + new string(c);
    }

    public static string Payload(Guid pieceId) => $"{Prefix}:{Version}:piece:{pieceId:N}";

    /// <summary>QR payload of the order bag label.</summary>
    public static string OrderPayload(Guid orderId) => $"{Prefix}:{Version}:order:{orderId:N}";

    public const string BagLabelMessage = "That's the bag label — scan the garment tags.";

    [GeneratedRegex("^G-?([23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{5,6})$", RegexOptions.IgnoreCase)]
    private static partial Regex PieceCodeRx();

    public static ScanTarget Parse(string? raw)
    {
        var s = (raw ?? "").Trim();
        if (s.Length == 0) return new(ScanKind.Invalid, Message: "Empty code.");
        if (s.Length > 200) return new(ScanKind.Invalid, Message: "That code is too long to be a Pezvo tag.");

        if (s.StartsWith(Prefix + ":", StringComparison.OrdinalIgnoreCase))
        {
            var parts = s.Split(':');
            if (parts.Length != 4) return new(ScanKind.Invalid, Message: "This Pezvo code is damaged or incomplete.");
            if (!string.Equals(parts[1], Version, StringComparison.OrdinalIgnoreCase))
                return new(ScanKind.Unsupported, Message: $"Tag format {parts[1]} isn't supported by this server.");
            var type = parts[2].ToLowerInvariant();
            if (type == "piece")
                return Guid.TryParseExact(parts[3], "N", out var id) || Guid.TryParse(parts[3], out id)
                    ? new(ScanKind.Piece, PieceId: id)
                    : new(ScanKind.Invalid, Message: "This garment tag is damaged or incomplete.");
            if (type == "order")
                return Guid.TryParseExact(parts[3], "N", out var oid) || Guid.TryParse(parts[3], out oid)
                    ? new(ScanKind.Order, OrderId: oid)
                    : new(ScanKind.Invalid, Message: "This order label is damaged or incomplete.");
            if (ReservedTypes.Contains(type))
                return new(ScanKind.Unsupported, Message: $"{type} tags aren't in use yet.");
            return new(ScanKind.Unsupported, Message: $"Unknown Pezvo tag type '{parts[2]}'.");
        }

        var m = PieceCodeRx().Match(s.Replace(" ", ""));
        if (m.Success) return new(ScanKind.Piece, PieceCode: "G-" + m.Groups[1].Value.ToUpperInvariant());

        // Anything else that looks like an order number (letters, digits, dashes).
        if (s.Length >= 4 && s.All(ch => char.IsLetterOrDigit(ch) || ch == '-' || ch == '/'))
            return new(ScanKind.Order, OrderNumber: s.ToUpperInvariant());

        return new(ScanKind.Invalid, Message: "Not a Pezvo garment tag or order number.");
    }
}
