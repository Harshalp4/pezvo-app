namespace Pezvo.API.Application.DTOs.Admin;

// ──── P&L / Earnings ────
public record PnlDto(
    decimal TotalRevenue,
    decimal TodayRevenue,
    decimal WeekRevenue,
    decimal MonthRevenue,
    int CapturedCount,
    int PendingCount,
    int FailedCount,
    int RefundedCount,
    decimal AvgOrderValue,
    decimal TotalCoinDiscount,
    decimal TotalStudentDiscount,
    decimal TotalAdminDiscount,
    decimal TotalExpressCharge,
    decimal TotalExpenses,
    decimal TotalRiderPayouts,
    decimal NetEarnings,
    List<DailyRevenueDto> DailyRevenue,
    // Pezvo Cash: used on paid orders, and credited to customers by source.
    // TotalCoinDiscount is historic (coins are no longer spent).
    decimal TotalWalletDiscount = 0,
    decimal TotalCashbackCredited = 0,
    decimal TotalRewardsCredited = 0,
    List<RewardSourceTotalDto>? RewardsBySource = null);

/// <summary>Pezvo Cash credited from one source (Cashback, Referral, GoldenHour, Streak, Game, ScratchWin, CoinsConverted, WelcomeBonus…).</summary>
public record RewardSourceTotalDto(string Source, decimal Amount, int Count);

public record DailyRevenueDto(DateOnly Date, decimal Revenue, int OrderCount);

// ──── Expenses ────
public record ExpenseDto(
    Guid Id,
    string Category,
    string Description,
    decimal Amount,
    DateOnly Date,
    string? Reference,
    DateTime CreatedAt);

public record CreateExpenseRequest(
    string Category,
    string Description,
    decimal Amount,
    DateOnly Date,
    string? Reference);

public record UpdateExpenseRequest(
    string? Category,
    string? Description,
    decimal? Amount,
    DateOnly? Date,
    string? Reference);

// ──── Payouts ────
public record RiderPayoutDto(
    Guid Id,
    Guid RiderId,
    string RiderName,
    string RiderPhone,
    decimal Amount,
    int DeliveryCount,
    DateOnly PeriodStart,
    DateOnly PeriodEnd,
    string Status,
    DateTime? PaidAt,
    string? Reference,
    string? Notes,
    DateTime CreatedAt);

public record CreatePayoutRequest(
    Guid RiderId,
    DateOnly PeriodStart,
    DateOnly PeriodEnd,
    string? Notes);

public record UpdatePayoutStatusRequest(
    string Status,
    string? Reference);

// Rider summary for payout generation screen
public record RiderPayoutSummaryDto(
    Guid RiderId,
    string Name,
    string Phone,
    int CompletedDeliveries,
    decimal AmountOwed,
    decimal AmountPaid);
