namespace Pezvo.API.Application.Services;

using System.Globalization;
using Pezvo.API.Application.Interfaces;

/// <summary>
/// Pure text helpers for the ops-app alarms (new pickup, item missing, no
/// rider accepted). Every alarm says what, where and when in 2–4 short lines;
/// the first line is the one Android shows when the alert is collapsed, so it
/// carries the most important bit (who/where + pickup time).
/// </summary>
public static class JobAlertText
{
    private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    /// <summary>First word of a name ("Priya Shah" → "Priya"); null when blank.</summary>
    public static string? FirstName(string? name)
    {
        var n = (name ?? "").Trim();
        if (n.Length == 0) return null;
        var first = n.Split(' ', StringSplitOptions.RemoveEmptyEntries)[0];
        return first.Length > 20 ? first[..20] : first;
    }

    private static string Clock(TimeOnly t, bool withMeridiem)
    {
        var h = t.Hour % 12 == 0 ? 12 : t.Hour % 12;
        var s = t.Minute == 0 ? h.ToString(Inv) : $"{h}:{t.Minute:00}";
        return withMeridiem ? $"{s} {(t.Hour < 12 ? "AM" : "PM")}" : s;
    }

    /// <summary>"2–4 PM", "11 AM–1 PM", "8:30–10 AM".</summary>
    public static string TimeRange(TimeOnly start, TimeOnly end)
    {
        var sameHalf = (start.Hour < 12) == (end.Hour < 12);
        return sameHalf
            ? $"{Clock(start, false)}–{Clock(end, true)}"
            : $"{Clock(start, true)}–{Clock(end, true)}";
    }

    /// <summary>
    /// "Today 2–4 PM", "Tomorrow 8–10 AM", "Sat 21 Dec 2–4 PM", or "As soon as
    /// possible" for an urgent pickup. Null when nothing is known.
    /// </summary>
    public static string? SlotLabel(DateOnly? date, TimeOnly? start, TimeOnly? end, DateOnly today, bool urgent)
    {
        if (urgent) return "As soon as possible";
        string? day = null;
        if (date is { } d)
        {
            day = d == today ? "Today"
                : d == today.AddDays(1) ? "Tomorrow"
                : d.ToString("ddd d MMM", Inv);
        }
        string? time = start is { } s && end is { } e ? TimeRange(s, e) : null;
        if (day == null && time == null) return null;
        return string.Join(" ", new[] { day, time }.Where(x => x != null));
    }

    /// <summary>"Dry clean, Ironing" (most items first), "+2 more" past two services.</summary>
    public static string? ServiceSummary(IEnumerable<(string? Name, int Qty)> lines)
    {
        var names = lines
            .Where(l => !string.IsNullOrWhiteSpace(l.Name))
            .GroupBy(l => l.Name!.Trim(), StringComparer.OrdinalIgnoreCase)
            .Select(g => (Name: g.First().Name!.Trim(), Qty: g.Sum(x => x.Qty)))
            .OrderByDescending(g => g.Qty)
            .Select(g => g.Name)
            .ToList();
        if (names.Count == 0) return null;
        var head = string.Join(", ", names.Take(2));
        return names.Count > 2 ? $"{head} +{names.Count - 2} more" : head;
    }

    /// <summary>"₹1,250" (no paise).</summary>
    public static string Rupees(decimal amount) => "₹" + Math.Round(amount).ToString("#,##0", Inv);

    /// <summary>Title of a new-pickup alarm: kind + order number.</summary>
    public static string NewJobTitle(string orderNumber, bool isUrgent, string care)
    {
        var kind = care switch
        {
            OrderCareKind.Express => "⚡ EXPRESS pickup",
            OrderCareKind.Premium => "★ PREMIUM pickup",
            _ => isUrgent ? "⚡ URGENT pickup" : "New pickup",
        };
        if (isUrgent && care != OrderCareKind.Regular) kind += " · URGENT";
        return string.IsNullOrWhiteSpace(orderNumber) ? kind : $"{kind} · {orderNumber}";
    }

    /// <summary>
    /// Body of a new-pickup alarm, one fact per line:
    ///   Priya, Thakurli · Today 2–4 PM
    ///   5 items · Dry clean, Ironing · ₹1,250
    ///   B-402, Sai Krupa, Thakurli East
    /// Missing facts are skipped; never empty.
    /// </summary>
    public static string NewJobBody(bool isUrgent, string? area, string? address, int itemCount, JobAlertDetails? d)
    {
        var name = FirstName(d?.CustomerFirstName);
        var place = Blank(area);
        var who = name != null && place != null ? $"{name}, {place}" : name ?? place ?? "New customer";
        var slot = Blank(d?.SlotLabel) ?? (isUrgent ? "As soon as possible" : null);
        var lines = new List<string> { slot != null ? $"{who} · {slot}" : who };

        var what = new List<string>();
        if (itemCount > 0) what.Add($"{itemCount} {(itemCount == 1 ? "item" : "items")}");
        if (Blank(d?.ServiceSummary) is { } svc) what.Add(svc);
        if (d?.Amount is > 0) what.Add(Rupees(d.Amount.Value));
        if (what.Count > 0) lines.Add(string.Join(" · ", what));

        var addr = Blank(address);
        if (addr != null && !string.Equals(addr, place, StringComparison.OrdinalIgnoreCase))
            lines.Add(addr.Length > 80 ? addr[..80] + "…" : addr);
        return string.Join("\n", lines);
    }

    /// <summary>Missing-garment alarm: "Item missing · PZV-…" + garment, colour, reason, who.</summary>
    public static (string Title, string Body) GarmentMissing(string orderNumber, string garment, string? colour,
        string reason, string? note, string? reportedBy)
    {
        var what = Blank(colour) is { } c ? $"{garment}, {c}" : garment;
        var lines = new List<string> { $"{what} · {reason}" };
        if (Blank(note) is { } n) lines.Add(n.Length > 80 ? n[..80] + "…" : n);
        if (FirstName(reportedBy) is { } who) lines.Add($"Reported by {who}");
        return ($"Item missing · {orderNumber}", string.Join("\n", lines));
    }

    /// <summary>No-rider-accepted alarm: minutes waiting + slot + area.</summary>
    public static (string Title, string Body) NoRiderAccepted(string orderNumber, int waitedMinutes,
        string? slotLabel, string? area, string? customerName)
    {
        var name = FirstName(customerName);
        var place = Blank(area);
        var who = name != null && place != null ? $"{name}, {place}" : name ?? place;
        var first = new List<string> { $"Waiting {waitedMinutes} min" };
        if (who != null) first.Add(who);
        var lines = new List<string> { string.Join(" · ", first) };
        if (Blank(slotLabel) is { } s) lines.Add($"Pickup: {s}");
        lines.Add("Assign a rider now. The customer is waiting.");
        return ($"No rider accepted · {orderNumber} ({waitedMinutes} min)", string.Join("\n", lines));
    }

    private static string? Blank(string? s) => string.IsNullOrWhiteSpace(s) ? null : s.Trim();
}
