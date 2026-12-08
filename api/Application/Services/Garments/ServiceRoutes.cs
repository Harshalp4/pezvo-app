namespace Pezvo.API.Application.Services.Garments;

using Pezvo.API.Domain.Enums;

/// <summary>
/// The one place that defines which steps each service route goes through.
/// Pure and static so it can be unit-tested and reused by every endpoint;
/// the server checks every move against this table, so hiding a button in
/// the app is never the only protection.
/// </summary>
public static class ServiceRoutes
{
    private static readonly IReadOnlyDictionary<ServiceRoute, PieceStage[]> Steps =
        new Dictionary<ServiceRoute, PieceStage[]>
        {
            [ServiceRoute.WashIron] = new[]
            {
                PieceStage.Received, PieceStage.Sorted, PieceStage.Spotting, PieceStage.Washing,
                PieceStage.Drying, PieceStage.Ironing, PieceStage.QualityCheck, PieceStage.Packed,
            },
            [ServiceRoute.WashFold] = new[]
            {
                PieceStage.Received, PieceStage.Sorted, PieceStage.Spotting, PieceStage.Washing,
                PieceStage.Drying, PieceStage.Folding, PieceStage.QualityCheck, PieceStage.Packed,
            },
            [ServiceRoute.IronOnly] = new[]
            {
                PieceStage.Received, PieceStage.Ironing, PieceStage.QualityCheck, PieceStage.Packed,
            },
            [ServiceRoute.Specialist] = new[]
            {
                PieceStage.Received, PieceStage.SpecialistProcessing, PieceStage.SpecialistReturned,
                PieceStage.QualityCheck, PieceStage.Packed,
            },
        };

    /// <summary>Steps only done when needed (stain spotting). They can be skipped.</summary>
    public static bool IsOptional(PieceStage s) => s == PieceStage.Spotting;

    public static IReadOnlyList<PieceStage> StepsFor(ServiceRoute route) => Steps[route];

    /// <summary>
    /// Route for a billing line. Driven by the service name the customer was
    /// billed for, falling back to the catalogue category.
    ///   Wash + Fold, Home Linen …      → WashFold
    ///   Wash + Iron, Premium Hand Wash → WashIron
    ///   Steam Press, Iron Only         → IronOnly
    ///   Dry Clean, shoes, leather, …   → Specialist
    /// </summary>
    public static ServiceRoute RouteFor(string? serviceName, string? category)
    {
        var n = (serviceName ?? "").Trim().ToLowerInvariant();
        var c = (category ?? "").Trim().ToLowerInvariant();
        if (n.Contains("wash") && n.Contains("fold")) return ServiceRoute.WashFold;
        if (n.Contains("wash") && (n.Contains("iron") || n.Contains("hand"))) return ServiceRoute.WashIron;
        if (n.Contains("steam") || n.Contains("press") || n.Contains("iron")) return ServiceRoute.IronOnly;
        if (n.Contains("dry clean")) return ServiceRoute.Specialist;
        if (c == "home_linen") return ServiceRoute.WashFold;
        if (n.Contains("fold")) return ServiceRoute.WashFold;
        return ServiceRoute.Specialist;
    }

    /// <summary>
    /// Forward moves allowed from a stage: the next step, plus the step after
    /// it when the next one is optional (skip spotting).
    /// </summary>
    public static IReadOnlyList<PieceStage> NextSteps(ServiceRoute route, PieceStage current)
    {
        var steps = Steps[route];
        if (current == PieceStage.Registered) return new[] { PieceStage.Received };
        var i = Array.IndexOf(steps, current);
        if (i < 0 || i == steps.Length - 1) return Array.Empty<PieceStage>();
        var next = new List<PieceStage> { steps[i + 1] };
        if (IsOptional(steps[i + 1]) && i + 2 < steps.Length) next.Add(steps[i + 2]);
        return next;
    }

    public static bool CanMoveForward(ServiceRoute route, PieceStage from, PieceStage to) =>
        NextSteps(route, from).Contains(to);

    /// <summary>Where a piece that fails QC may be sent back to (rework).</summary>
    public static IReadOnlyList<PieceStage> ReworkTargets(ServiceRoute route) => route switch
    {
        ServiceRoute.WashIron => new[] { PieceStage.Spotting, PieceStage.Washing, PieceStage.Ironing },
        ServiceRoute.WashFold => new[] { PieceStage.Spotting, PieceStage.Washing, PieceStage.Folding },
        ServiceRoute.IronOnly => new[] { PieceStage.Ironing },
        ServiceRoute.Specialist => new[] { PieceStage.SpecialistProcessing },
        _ => Array.Empty<PieceStage>(),
    };

    public static string Abbrev(ServiceRoute route) => route switch
    {
        ServiceRoute.WashIron => "W+I",
        ServiceRoute.WashFold => "W+F",
        ServiceRoute.IronOnly => "IRON",
        ServiceRoute.Specialist => "SPEC",
        _ => "",
    };

    public static string Label(ServiceRoute route) => route switch
    {
        ServiceRoute.WashIron => "Wash + Iron",
        ServiceRoute.WashFold => "Wash + Fold",
        ServiceRoute.IronOnly => "Iron only",
        ServiceRoute.Specialist => "Specialist cleaning",
        _ => route.ToString(),
    };
}
