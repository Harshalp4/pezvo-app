namespace Pezvo.API.Domain.Entities;

public class RefreshToken
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string Token { get; set; } = string.Empty;
    public string TokenHash { get; set; } = string.Empty;
    public DateTime ExpiresAt { get; set; }
    public DateTime CreatedAt { get; set; } = DateTime.UtcNow;
    public bool IsRevoked { get; set; }
    /// <summary>Issued by an admin-panel login; refresh keeps admin rights.</summary>
    public bool IsAdminSession { get; set; }

    public User User { get; set; } = null!;
}
