namespace Pezvo.API.Domain.Entities;

/// <summary>
/// One record per game play. Used to enforce daily play limits and to
/// track coins awarded from the lightweight in-app games.
/// </summary>
public class GamePlay
{
    public Guid Id { get; set; }
    public Guid UserId { get; set; }
    public string GameType { get; set; } = string.Empty; // "bubble_pop", "sock_match"
    public int Score { get; set; }
    public int CoinsAwarded { get; set; }
    public DateTime PlayedAt { get; set; } = DateTime.UtcNow;

    public User User { get; set; } = null!;
}
