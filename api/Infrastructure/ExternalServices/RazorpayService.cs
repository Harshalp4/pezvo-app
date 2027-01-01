namespace Pezvo.API.Infrastructure.ExternalServices;

using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Enums;
using Pezvo.API.Infrastructure.Data;

public class RazorpayService : IPaymentService
{
    private readonly AppDbContext _context;
    private readonly IConfiguration _config;
    private readonly INotificationService _notificationService;
    private readonly IRealtimePusher _pusher;
    private readonly ILogger<RazorpayService> _logger;

    public RazorpayService(
        AppDbContext context,
        IConfiguration config,
        INotificationService notificationService,
        IRealtimePusher pusher,
        ILogger<RazorpayService> logger)
    {
        _context = context;
        _config = config;
        _notificationService = notificationService;
        _pusher = pusher;
        _logger = logger;
    }

    public async Task<Result<bool>> HandleWebhookAsync(string payload, string signature)
    {
        var webhookSecret = _config["RazorpaySettings:WebhookSecret"];
        // The placeholder from appsettings is public (it's in the repo): with it
        // anyone could sign a fake "payment captured". Refuse until a real
        // secret is set in the environment.
        if (string.IsNullOrWhiteSpace(webhookSecret)
            || webhookSecret.StartsWith("your_", StringComparison.OrdinalIgnoreCase)
            || webhookSecret.Length < 12)
        {
            _logger.LogError("Razorpay webhook rejected: RazorpaySettings:WebhookSecret is not configured");
            return Result<bool>.Unauthorized("Webhook not configured");
        }
        if (!VerifySignature(payload, signature, webhookSecret))
            return Result<bool>.Unauthorized("Invalid webhook signature");

        try
        {
            var json = System.Text.Json.JsonDocument.Parse(payload);
            var eventType = json.RootElement.GetProperty("event").GetString();

            if (eventType == "payment.captured")
            {
                var paymentEntity = json.RootElement.GetProperty("payload").GetProperty("payment").GetProperty("entity");
                var razorpayOrderId = paymentEntity.GetProperty("order_id").GetString();
                var razorpayPaymentId = paymentEntity.GetProperty("id").GetString();

                var order = await _context.Orders.FirstOrDefaultAsync(o => o.RazorpayOrderId == razorpayOrderId);
                if (order != null)
                {
                    order.PaymentStatus = PaymentStatus.Captured;
                    order.RazorpayPaymentId = razorpayPaymentId;
                    order.Status = OrderStatus.Confirmed;
                    await _context.SaveChangesAsync();

                    // No referral reward here: share & earn pays when the friend's
                    // first order is DELIVERED (RewardsService.OnOrderDeliveredAsync).
                    // Paying on capture let a paid-then-cancelled order keep it.

                    await _notificationService.SendNotificationAsync(order.UserId,
                        "Payment Confirmed", $"Payment for order {order.OrderNumber} confirmed!",
                        NotificationType.OrderUpdate, order.Id);

                    // The order is now Confirmed and available for pickup (not yet
                    // assigned). Push NewJobAvailable to the Rider role group so any
                    // connected rider/operator dashboard refreshes immediately rather
                    // than waiting on its 20s poll. Fire-and-forget — a hub failure
                    // must never fail the webhook.
                    try
                    {
                        await _pusher.PushToRoleAsync("Rider", "NewJobAvailable", new
                        {
                            orderId = order.Id,
                            orderNumber = order.OrderNumber,
                        });
                    }
                    catch (Exception pushEx)
                    {
                        _logger.LogWarning(pushEx,
                            "NewJobAvailable push failed for order {OrderNumber}", order.OrderNumber);
                    }

                    _logger.LogInformation("Payment captured for order {OrderNumber}", order.OrderNumber);
                }
            }
            else if (eventType == "payment.failed")
            {
                var paymentEntity = json.RootElement.GetProperty("payload").GetProperty("payment").GetProperty("entity");
                var razorpayOrderId = paymentEntity.GetProperty("order_id").GetString();

                var order = await _context.Orders.FirstOrDefaultAsync(o => o.RazorpayOrderId == razorpayOrderId);
                if (order != null)
                {
                    order.PaymentStatus = PaymentStatus.Failed;
                    await _context.SaveChangesAsync();

                    await _notificationService.SendNotificationAsync(order.UserId,
                        "Payment Failed", $"Payment for order {order.OrderNumber} failed. Please retry.",
                        NotificationType.OrderUpdate, order.Id);

                    _logger.LogWarning("Payment failed for order {OrderNumber}", order.OrderNumber);
                }
            }

            return Result<bool>.Success(true);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Error processing Razorpay webhook");
            return Result<bool>.Failure("Webhook processing failed");
        }
    }

    private static bool VerifySignature(string payload, string signature, string secret)
    {
        var keyBytes = Encoding.UTF8.GetBytes(secret);
        var payloadBytes = Encoding.UTF8.GetBytes(payload);
        using var hmac = new HMACSHA256(keyBytes);
        var computedHash = hmac.ComputeHash(payloadBytes);
        var computedSignature = Convert.ToHexString(computedHash).ToLowerInvariant();
        return CryptographicOperations.FixedTimeEquals(
            Encoding.UTF8.GetBytes(computedSignature),
            Encoding.UTF8.GetBytes(signature));
    }
}
