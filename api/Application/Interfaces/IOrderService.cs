namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Order;

public interface IOrderService
{
    Task<Result<OrderDetailDto>> CreateOrderAsync(Guid userId, CreateOrderRequest request);
    // Walk-in / counter order created by an operator (operatorUserId) for a
    // customer resolved/created by phone. Skips pickup + coupons/coins.
    Task<Result<OrderDetailDto>> CreateCounterOrderAsync(Guid operatorUserId, CounterOrderRequest request);
    Task<Result<OrderDetailDto>> CreateOrderForCustomerAsync(Guid operatorUserId, AdminCreateOrderRequest request);
    Task<Result<PaginatedResponse<OrderDto>>> GetUserOrdersAsync(Guid userId, int page, int pageSize);
    Task<Result<OrderDetailDto>> GetOrderDetailAsync(Guid orderId, Guid userId);
    Task<Result<OrderDetailDto>> UpdateOrderStatusAsync(Guid orderId, string status);
    /// <summary>
    /// Replaces the items on an existing order (rider/facility "add at pickup" flow).
    /// Recalculates SubTotal/TotalAmount from current catalog prices, flips
    /// IsAwaitingCount to false, and broadcasts OrderUpdated via SignalR.
    /// </summary>
    Task<Result<OrderPreviewDto>> PreviewOrderAsync(Guid userId, CreateOrderRequest request);
    Task<Result<OrderDetailDto>> UpdateOrderItemsAsync(Guid orderId, List<OrderItemRequest> items, string? careLevel = null);
    /// <summary>
    /// Customer-initiated cancellation. Only allowed in pre-pickup statuses
    /// (Pending / Confirmed / RiderAssigned). Cancels any active rider
    /// assignment, refunds redeemed coins, and broadcasts OrderUpdated via
    /// SignalR so the rider's job list refreshes.
    /// </summary>
    Task<Result<OrderDetailDto>> CancelOrderAsync(Guid orderId, Guid userId, string? reason);
    Task<Result<OrderDetailDto>> RescheduleOrderAsync(Guid orderId, Guid userId, Guid? pickupSlotId, DateOnly? pickupDate);
    Task<Result<OrderDetailDto>> ChangeOrderAddressAsync(Guid orderId, Guid userId, Guid addressId);
    Task<Result<OrderDetailDto>> RepeatOrderAsync(Guid userId, RepeatOrderRequest request);
    Task<Result<bool>> SubmitRatingAsync(Guid userId, Guid orderId, int rating, string? comment);
    Task<Result<List<SlotDto>>> GetAvailableSlotsAsync(DateOnly date);
    /// Before an admin hard-deletes an open order: give back the coins, wallet
    /// money, coupon and promo use it holds (no-op for cancelled/delivered).
    Task ReleaseBenefitsBeforeDeleteAsync(Guid orderId);
}
