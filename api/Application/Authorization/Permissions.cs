namespace Pezvo.API.Application.Authorization;

/// <summary>
/// The RBAC permission catalog + the request-path → required-permission map used
/// to enforce access centrally on the admin API. Permission keys are grouped by
/// area; a role is simply a set of these keys. The "Admin" system role holds the
/// wildcard "*" and passes every check.
/// </summary>
public static class Permissions
{
    public const string Wildcard = "*";

    public const string AlarmsStopOrder = "alarms.stop_order";
    public const string OrdersMarkTest = "orders.mark_test";
    public const string AlarmsSettings = "alarms.settings";
    public const string RewardsConvertCoins = "rewards.convert_coins";

    // ── Catalog: area → capabilities (key + label) ──────────────────────────
    public record Capability(string Key, string Label, bool Danger = false);
    public record Area(string Name, string Icon, IReadOnlyList<Capability> Caps);

    public static readonly IReadOnlyList<Area> Catalog = new List<Area>
    {
        new("Dashboard", "📊", new List<Capability> {
            new("dashboard.view", "View"),
        }),
        new("Orders", "📦", new List<Capability> {
            new("orders.view", "View"),
            new("orders.create", "Create (phone order)"),
            new("orders.edit", "Update status"),
            new("orders.assign", "Assign / reassign"),
            new("orders.delete", "Delete", Danger: true),
        }),
        new("Facility desk", "🧺", new List<Capability> {
            new("facility.desk", "Receive bags, count, tag, scan, release and move stages"),
        }),
        new("Customers", "👥", new List<Capability> {
            new("customers.view", "View"),
            new("customers.manage", "Disable / delete", Danger: true),
        }),
        new("Riders", "🛵", new List<Capability> {
            new("riders.view", "View"),
            new("riders.manage", "Manage"),
        }),
        new("Staff", "👷", new List<Capability> {
            new("staff.view", "View"),
            new("staff.manage", "Manage"),
        }),
        new("Slots", "🗓️", new List<Capability> {
            new("slots.view", "View"),
            new("slots.manage", "Manage"),
        }),
        new("Coupons", "🏷️", new List<Capability> {
            new("coupons.view", "View"),
            new("coupons.manage", "Manage"),
        }),
        new("Service Zones", "📍", new List<Capability> {
            new("zones.view", "View"),
            new("zones.manage", "Manage"),
        }),
        new("Marketing", "📣", new List<Capability> {
            new("marketing.view", "View marketing sources & channels"),
            new("marketing.manage", "Manage (channels & spend, welcome popup, care terms, notifications, customer reviews)"),
        }),
        new("Banners", "🖼️", new List<Capability> {
            new("banners.view", "View"),
            new("banners.manage", "Create, schedule, pause, upload media"),
        }),
        new("Finance", "💹", new List<Capability> {
            new("finance.view", "View (P&L, expenses, payouts)"),
        }),
        new("Alarms & test orders", "🔕", new List<Capability> {
            new(AlarmsStopOrder, "Stop alarm for an order (Silent / Off, and the button on a ringing alarm)"),
            new(OrdersMarkTest, "Mark test orders & test customers"),
            new(AlarmsSettings, "Change shop alarm settings: quiet hours, test-order alarm mode"),
        }),
        new("Rewards", "🎁", new List<Capability> {
            new(RewardsConvertCoins, "Convert all customers' coins to Pezvo Cash", Danger: true),
        }),
        new("Settings", "⚙️", new List<Capability> {
            new("settings.manage", "Manage"),
        }),
        new("Roles & Access", "🛡️", new List<Capability> {
            new("roles.manage", "Manage roles & permissions"),
        }),
    };

    public static readonly IReadOnlyList<string> AllKeys =
        Catalog.SelectMany(a => a.Caps).Select(c => c.Key).ToList();

    /// <summary>Default permissions for the seeded Telecaller role.</summary>
    public static readonly IReadOnlyList<string> TelecallerDefaults = new[]
    {
        "dashboard.view", "orders.view", "orders.create", "customers.view", "slots.view",
    };

    // ── Ops app roles ───────────────────────────────────────────────────────
    // Ops app logins (riders, facility staff, shop operators) carry no admin
    // role. Their permissions come from one RBAC role per staff type, shown on
    // the Roles & Access page like any other role (no emails).
    public const string OpsOperatorRole = "Ops app · Shop operator";
    public const string OpsRiderRole = "Ops app · Rider";
    public const string OpsFacilityRole = "Ops app · Facility staff";

    /// <summary>(role name, staff UserRole name, default permissions) of the seeded ops roles.</summary>
    public static readonly IReadOnlyList<(string Name, string StaffRole, string[] Defaults)> OpsRoles = new[]
    {
        // The shop may stop alarms and mark test orders out of the box.
        (OpsOperatorRole, "Operator", new[] { AlarmsStopOrder, OrdersMarkTest }),
        // Riders and facility staff get nothing until an admin ticks it.
        (OpsRiderRole, "Rider", Array.Empty<string>()),
        (OpsFacilityRole, "FacilityStaff", Array.Empty<string>()),
    };

    /// <summary>
    /// Resolve the permission an admin request requires, from its method + path.
    /// Returns null when the path is not a guarded admin resource (in which case
    /// the caller default-denies non-admins). Longest / most-specific rules win.
    /// </summary>
    public static string? RequiredFor(string method, string path)
    {
        path = path.ToLowerInvariant();
        var isGet = method.Equals("GET", StringComparison.OrdinalIgnoreCase);
        var isDelete = method.Equals("DELETE", StringComparison.OrdinalIgnoreCase);

        // Offer ribbons are banner-family marketing content. Checked first so no
        // broader rule below can ever claim the path.
        if (path.Contains("/admin/offer-ribbons"))
            return isGet ? "banners.view" : "banners.manage";

        // Money moved by hand into a customer's wallet: full admins only.
        if (path.Contains("/admin/users/") && path.Contains("/wallet"))
            return "settings.manage";
        // Sections that used to skip the role check (see AdminPermissionMiddleware).
        if (path.Contains("/admin/gift-cards"))
            return isGet ? "coupons.view" : "coupons.manage";
        if (path.Contains("/admin/users") || path.Contains("/admin/discounts")
            || path.Contains("/admin/leads"))
            return isGet ? "customers.view" : "customers.manage";
        if (path.Contains("/admin/insights")) return "dashboard.view";
        if (path.Contains("/admin/analytics")) return "marketing.view";
        if (path.Contains("/admin/service-zones"))
            return isGet ? "zones.view" : "zones.manage";

        // Order-specific (most specific first)
        if (path.Contains("/admin/orders"))
        {
            if (isDelete) return "orders.delete";
            // Historical / bulk import of pre-app orders is a create action.
            if (path.Contains("/admin/orders/import") || path.Contains("/admin/orders/historical"))
                return "orders.create";
            if (path.Contains("/assign")) return "orders.assign";
            if (isGet) return "orders.view";
            // POST to the collection root = create a phone order on behalf of a customer.
            var isPost = method.Equals("POST", StringComparison.OrdinalIgnoreCase);
            if (isPost && (path.EndsWith("/admin/orders") || path.EndsWith("/admin/orders/")))
                return "orders.create";
            return "orders.edit"; // POST/PUT status changes etc.
        }
        // Scan lookup is read-only order data.
        if (path.Contains("/admin/lookup")) return "orders.view";
        if (path.Contains("/admin/dashboard")) return "dashboard.view";
        // "Needs attention today" panel on the dashboard (read-only).
        if (path.Contains("/admin/attention")) return "dashboard.view";
        if (path.Contains("/admin/customers") || path.Contains("/admin/student-verifications")
            || path.Contains("/admin/referrals"))
            return isGet ? "customers.view" : "customers.manage";
        if (path.Contains("/admin/riders"))
            return isGet ? "riders.view" : "riders.manage";
        if (path.Contains("/admin/staff"))
            return isGet ? "staff.view" : "staff.manage";
        if (path.Contains("/admin/slots"))
            return isGet ? "slots.view" : "slots.manage";
        if (path.Contains("/admin/promo") || path.Contains("/admin/coupon"))
            return isGet ? "coupons.view" : "coupons.manage";
        if (path.Contains("/admin/zone"))
            return isGet ? "zones.view" : "zones.manage";
        if (path.Contains("/admin/banner"))
            return isGet ? "banners.view" : "banners.manage";
        // Marketing → Channels / Sources (tracked links, spend, attribution report).
        if (path.Contains("/admin/marketing"))
            return isGet ? "marketing.view" : "marketing.manage";
        // Marketing → Customer reviews (real testimonials shown on pezvo.in).
        if (path.Contains("/admin/testimonials"))
            return isGet ? "marketing.view" : "marketing.manage";
        if (path.Contains("/admin/welcome-popup")
            || path.Contains("/admin/care-terms")
            || path.Contains("/admin/notification")
            || path.Contains("/admin/broadcast"))
            return "marketing.manage";
        if (path.Contains("/admin/pnl") || path.Contains("/admin/finance")
            || path.Contains("/admin/expense") || path.Contains("/admin/payout")
            || path.Contains("/admin/earnings"))
            return "finance.view";
        // Coins → Pezvo Cash: preview with settings access, the run itself
        // needs its own permission (the Admin role's "*" includes it).
        if (path.Contains("/admin/rewards/convert-coins"))
            return isGet ? "settings.manage" : RewardsConvertCoins;
        if (path.Contains("/admin/settings") || path.Contains("/admin/config"))
            return "settings.manage";
        if (path.Contains("/admin/roles") || path.Contains("/admin/permissions"))
            return "roles.manage";

        // Unknown admin path → require full access (Admin only) by default.
        return "settings.manage";
    }
}
