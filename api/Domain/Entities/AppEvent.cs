namespace Pezvo.API.Domain.Entities;

/// One customer action reported by the app or web app (app_opened,
/// service_viewed, item_added, order_placed…). First-party product analytics:
/// no phone numbers, emails, names or addresses are stored here.
public class AppEvent
{
    public Guid Id { get; set; }
    /// snake_case event name, e.g. "item_added" (max 64).
    public string Name { get; set; } = string.Empty;
    /// Signed-in customer, when a valid Bearer token was sent (never from the body).
    public Guid? UserId { get; set; }
    /// Random per-install id, so guests and pre-login steps can be counted.
    public string AnonymousId { get; set; } = string.Empty;
    public string? SessionId { get; set; }
    /// "ios" | "android" | "web".
    public string Platform { get; set; } = string.Empty;
    public string? AppVersion { get; set; }
    public string? Screen { get; set; }
    /// Event details as a JSON object (jsonb, default "{}"), PII keys stripped, max 4 KB.
    public string PropertiesJson { get; set; } = "{}";
    /// When it happened on the device (clamped by the server).
    public DateTime OccurredAt { get; set; }
    public DateTime ReceivedAt { get; set; } = DateTime.UtcNow;
}
