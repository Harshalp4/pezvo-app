namespace Pezvo.API.Application.Services;

using System.Globalization;
using System.Text;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Domain.Enums;

/// <summary>
/// Pure, database-free rules for importing historical orders: the CSV column
/// contract, parsing, grouping of item rows into orders, field validation and
/// IST date handling. Kept separate so it can be unit-tested and so the CSV
/// sample and the parser can never disagree about the format.
/// </summary>
public static class OrderImportPolicy
{
    public const int MaxOrdersPerBatch = 1000;
    public const int MaxRowsPerFile = 5000;

    /// <summary>Column order of the sample file. Header matching is case/space/underscore-insensitive.</summary>
    public static readonly string[] Columns =
    {
        "order_ref", "customer_name", "phone", "order_date", "delivered_date", "status",
        "payment_status", "payment_method", "service", "garment", "quantity", "price_per_piece",
        "discount", "notes", "address", "pincode",
    };

    public static readonly string[] Statuses = { "Delivered", "Cancelled" };
    public static readonly string[] PaymentStatuses = { "Paid", "Pending", "Refunded" };
    public static readonly string[] PaymentMethods = { "Cash", "UPI", "Online" };

    private static readonly TimeZoneInfo Ist = TimeZoneInfo.FindSystemTimeZoneById("Asia/Kolkata");

    // ── Sample file ───────────────────────────────────────────────────────

    /// <summary>
    /// Builds the sample CSV using real catalogue names so a user can copy the
    /// exact spelling. Two orders: one with two lines, one single line.
    /// </summary>
    public static string BuildSampleCsv(IReadOnlyList<(string Service, string? Garment, decimal Price)> examples)
    {
        var sb = new StringBuilder();
        sb.AppendLine(string.Join(",", Columns));
        var a = examples.Count > 0 ? examples[0] : ("Dry Clean", "Shirt", 79m);
        var b = examples.Count > 1 ? examples[1] : ("Steam Press", null, 19m);
        var today = TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, Ist).Date;
        var d1 = today.AddDays(-30).ToString("yyyy-MM-dd");
        var d2 = today.AddDays(-28).ToString("yyyy-MM-dd");
        var d3 = today.AddDays(-10).ToString("yyyy-MM-dd");
        sb.AppendLine(Row("BILL-1001", "Asha Patil", "9876543210", d1, d2, "Delivered", "Paid", "UPI",
            a.Item1, a.Item2 ?? "", "2", a.Item3.ToString(CultureInfo.InvariantCulture), "0", "Old shop register", "Sector 21, Kharghar", "410210"));
        sb.AppendLine(Row("BILL-1001", "Asha Patil", "9876543210", d1, d2, "Delivered", "Paid", "UPI",
            b.Item1, b.Item2 ?? "", "5", b.Item3.ToString(CultureInfo.InvariantCulture), "", "", "", ""));
        sb.AppendLine(Row("BILL-1002", "Rohan Mehta", "9123456780", d3, d3, "Delivered", "Pending", "Cash",
            a.Item1, a.Item2 ?? "", "1", "", "20", "Discount given at counter", "", ""));
        return sb.ToString();
    }

    private static string Row(params string[] cells) => string.Join(",", cells.Select(Quote));

    private static string Quote(string s) =>
        s.Contains(',') || s.Contains('"') || s.Contains('\n') ? "\"" + s.Replace("\"", "\"\"") + "\"" : s;

    // ── CSV parsing ───────────────────────────────────────────────────────

    /// <summary>RFC 4180-style parser: quoted fields, doubled quotes, CR/LF line ends, BOM.</summary>
    public static List<string[]> ParseCsv(string text)
    {
        var rows = new List<string[]>();
        if (string.IsNullOrEmpty(text)) return rows;
        if (text[0] == '﻿') text = text[1..];

        var row = new List<string>();
        var cell = new StringBuilder();
        var inQuotes = false;
        for (var i = 0; i < text.Length; i++)
        {
            var c = text[i];
            if (inQuotes)
            {
                if (c == '"')
                {
                    if (i + 1 < text.Length && text[i + 1] == '"') { cell.Append('"'); i++; }
                    else inQuotes = false;
                }
                else cell.Append(c);
                continue;
            }
            switch (c)
            {
                case '"': inQuotes = true; break;
                case ',': row.Add(cell.ToString()); cell.Clear(); break;
                case '\r': break;
                case '\n':
                    row.Add(cell.ToString()); cell.Clear();
                    if (row.Any(x => x.Trim().Length > 0)) rows.Add(row.ToArray());
                    row.Clear();
                    break;
                default: cell.Append(c); break;
            }
        }
        row.Add(cell.ToString());
        if (row.Any(x => x.Trim().Length > 0)) rows.Add(row.ToArray());
        return rows;
    }

    private static string NormalizeHeader(string h) =>
        new string(h.Trim().ToLowerInvariant().Where(ch => char.IsLetterOrDigit(ch)).ToArray());

    /// <summary>
    /// Turns CSV text into orders. Rows sharing an order_ref become one order
    /// with several item lines; header fields are taken from the first row of
    /// the group and later rows may leave them blank.
    /// </summary>
    public static ParseCsvResponse ParseOrders(string csvText)
    {
        var errors = new List<ImportRowError>();
        var rows = ParseCsv(csvText);
        if (rows.Count == 0)
            return new ParseCsvResponse(new(), new() { new(0, "The file is empty") }, 0);
        if (rows.Count - 1 > MaxRowsPerFile)
            return new ParseCsvResponse(new(), new() { new(0, $"Too many rows (max {MaxRowsPerFile})") }, rows.Count - 1);

        var header = rows[0].Select(NormalizeHeader).ToList();
        var index = new Dictionary<string, int>();
        foreach (var col in Columns)
        {
            var i = header.IndexOf(NormalizeHeader(col));
            if (i >= 0) index[col] = i;
        }
        foreach (var required in new[] { "order_ref", "customer_name", "phone", "order_date", "service", "quantity" })
            if (!index.ContainsKey(required))
                errors.Add(new(1, $"Missing column '{required}'"));
        if (errors.Count > 0) return new ParseCsvResponse(new(), errors, rows.Count - 1);

        string Cell(string[] r, string col) =>
            index.TryGetValue(col, out var i) && i < r.Length ? r[i].Trim() : string.Empty;

        var orders = new List<ImportOrderDto>();
        var byRef = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);

        for (var r = 1; r < rows.Count; r++)
        {
            var row = rows[r];
            var lineNo = r + 1;
            var orderRef = Cell(row, "order_ref");
            if (string.IsNullOrWhiteSpace(orderRef)) { errors.Add(new(lineNo, "order_ref is blank")); continue; }

            var qtyText = Cell(row, "quantity");
            if (!int.TryParse(qtyText, out var qty) || qty < 1)
            { errors.Add(new(lineNo, $"quantity '{qtyText}' must be a whole number of 1 or more")); continue; }

            decimal? price = null;
            var priceText = Cell(row, "price_per_piece");
            if (priceText.Length > 0)
            {
                if (!decimal.TryParse(priceText, NumberStyles.Number, CultureInfo.InvariantCulture, out var p) || p < 0)
                { errors.Add(new(lineNo, $"price_per_piece '{priceText}' is not a valid amount")); continue; }
                price = p;
            }

            var item = new ImportOrderItemDto(Cell(row, "service"), Blank(Cell(row, "garment")), qty, price);
            if (string.IsNullOrWhiteSpace(item.Service)) { errors.Add(new(lineNo, "service is blank")); continue; }

            if (byRef.TryGetValue(orderRef, out var existingIdx))
            {
                orders[existingIdx].Items.Add(item);
                continue;
            }

            decimal? discount = null;
            var discText = Cell(row, "discount");
            if (discText.Length > 0)
            {
                if (!decimal.TryParse(discText, NumberStyles.Number, CultureInfo.InvariantCulture, out var d) || d < 0)
                { errors.Add(new(lineNo, $"discount '{discText}' is not a valid amount")); continue; }
                discount = d;
            }

            var order = new ImportOrderDto(
                orderRef.Trim(),
                Cell(row, "customer_name"),
                Cell(row, "phone"),
                Cell(row, "order_date"),
                Blank(Cell(row, "delivered_date")),
                Blank(Cell(row, "status")),
                Blank(Cell(row, "payment_status")),
                Blank(Cell(row, "payment_method")),
                discount,
                Blank(Cell(row, "notes")),
                Blank(Cell(row, "address")),
                Blank(Cell(row, "pincode")),
                new List<ImportOrderItemDto> { item });
            byRef[orderRef] = orders.Count;
            orders.Add(order);
        }

        return new ParseCsvResponse(orders, errors, rows.Count - 1);
    }

    private static string? Blank(string s) => string.IsNullOrWhiteSpace(s) ? null : s;

    // ── Field validation (structure only; catalogue lookups happen in the service) ──

    public static string? NormalizePhone(string? raw)
    {
        var digits = new string((raw ?? string.Empty).Where(char.IsDigit).ToArray());
        if (digits.Length == 12 && digits.StartsWith("91")) digits = digits[2..];
        if (digits.Length == 11 && digits.StartsWith("0")) digits = digits[1..];
        if (digits.Length != 10 || digits[0] < '6') return null;
        return "+91" + digits;
    }

    public static DateOnly? ParseDate(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var formats = new[] { "yyyy-MM-dd", "dd/MM/yyyy", "dd-MM-yyyy", "d/M/yyyy", "d-M-yyyy", "yyyy/MM/dd" };
        foreach (var f in formats)
            if (DateOnly.TryParseExact(text.Trim(), f, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d))
                return d;
        return null;
    }

    public static OrderStatus? ParseStatus(string? s) => (s ?? "Delivered").Trim().ToLowerInvariant() switch
    {
        "delivered" or "completed" or "done" => OrderStatus.Delivered,
        "cancelled" or "canceled" => OrderStatus.Cancelled,
        _ => null,
    };

    public static PaymentStatus? ParsePaymentStatus(string? s) => (s ?? "Paid").Trim().ToLowerInvariant() switch
    {
        "paid" or "captured" => PaymentStatus.Captured,
        "pending" or "unpaid" or "due" => PaymentStatus.Pending,
        "refunded" => PaymentStatus.Refunded,
        _ => null,
    };

    /// <summary>Returns (ok, method). ok=false means the text was not recognised.</summary>
    public static (bool Ok, PaymentMethod? Method) ParsePaymentMethod(string? s)
    {
        if (string.IsNullOrWhiteSpace(s)) return (true, null);
        return s.Trim().ToLowerInvariant() switch
        {
            "cash" => (true, PaymentMethod.Cash),
            "upi" or "gpay" or "phonepe" or "paytm" => (true, PaymentMethod.Upi),
            "online" or "razorpay" or "card" => (true, PaymentMethod.Razorpay),
            _ => (false, null),
        };
    }

    /// <summary>Structural validation of one order. Returns the first problem or null.</summary>
    public static string? Validate(ImportOrderDto o, DateOnly todayIst)
    {
        if (string.IsNullOrWhiteSpace(o.OrderRef) || o.OrderRef.Trim().Length > 100)
            return "order_ref is required (max 100 characters)";
        if (string.IsNullOrWhiteSpace(o.CustomerName) || o.CustomerName.Trim().Length < 2)
            return "customer_name is required";
        if (NormalizePhone(o.Phone) == null)
            return "phone must be a valid 10-digit Indian mobile number";
        var orderDate = ParseDate(o.OrderDate);
        if (orderDate == null) return "order_date must be a date like 2026-08-15";
        if (orderDate > todayIst) return "order_date cannot be in the future";
        if (orderDate < new DateOnly(2015, 1, 1)) return "order_date is unrealistically old";
        if (o.DeliveredDate != null)
        {
            var delivered = ParseDate(o.DeliveredDate);
            if (delivered == null) return "delivered_date must be a date like 2026-08-17";
            if (delivered < orderDate) return "delivered_date cannot be before order_date";
            if (delivered > todayIst) return "delivered_date cannot be in the future";
        }
        if (ParseStatus(o.Status) == null) return "status must be Delivered or Cancelled";
        if (ParsePaymentStatus(o.PaymentStatus) == null) return "payment_status must be Paid, Pending or Refunded";
        if (!ParsePaymentMethod(o.PaymentMethod).Ok) return "payment_method must be Cash, UPI or Online";
        if (o.Discount is < 0) return "discount cannot be negative";
        if (o.Items == null || o.Items.Count == 0) return "at least one item line is required";
        if (o.Items.Count > 50) return "too many item lines for one order (max 50)";
        foreach (var it in o.Items)
        {
            if (string.IsNullOrWhiteSpace(it.Service)) return "service is blank on an item line";
            if (it.Quantity < 1 || it.Quantity > 500) return "quantity must be between 1 and 500";
            if (it.PricePerPiece is < 0) return "price_per_piece cannot be negative";
        }
        if (o.Pincode != null && !(o.Pincode.Trim().Length == 6 && o.Pincode.Trim().All(char.IsDigit)))
            return "pincode must be 6 digits";
        return null;
    }

    public static DateOnly TodayIst() =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, Ist));

    /// <summary>An IST wall-clock time on a calendar day, as a UTC instant.</summary>
    public static DateTime IstInstant(DateOnly day, int hour, int minute = 0)
    {
        var local = new DateTime(day.Year, day.Month, day.Day, hour, minute, 0, DateTimeKind.Unspecified);
        return TimeZoneInfo.ConvertTimeToUtc(local, Ist);
    }

    public static decimal Round2(decimal v) => Math.Round(v, 2, MidpointRounding.AwayFromZero);
}
