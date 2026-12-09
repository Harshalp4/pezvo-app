namespace Pezvo.API.Domain.Entities;

/// One push token per signed-in device (phone app, web app browser, ops app).
/// A person can have several; every one of them gets the push. Rows are kept
/// in sync automatically whenever User.FcmToken is saved (see AppDbContext),
/// and tokens Firebase reports as dead are removed after a send.
public class DeviceToken
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string Token { get; set; } = string.Empty;
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public DateTime UpdatedAt { get; set; } = DateTime.UtcNow;
}
