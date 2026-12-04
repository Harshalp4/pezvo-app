namespace Pezvo.API.Application.Services;

using Pezvo.API.Domain.Enums;

public static class PickupConfirmationPolicy
{
    public static string? Validate(OrderStatus status, bool awaitingCount,
        IEnumerable<int> quantities, int confirmedCount)
    {
        if (status is not (OrderStatus.Pending or OrderStatus.Confirmed
            or OrderStatus.RiderAssigned or OrderStatus.PickupInProgress))
            return "This order can no longer be picked up. Refresh the job.";
        var items = quantities.ToArray();
        if (awaitingCount || items.Length == 0 || items.Any(q => q <= 0))
            return "Save the item count before confirming pickup.";
        if (confirmedCount <= 0 || items.Sum(q => (long)q) != confirmedCount)
            return "The count has changed. Review the saved items before confirming pickup.";
        // Photos may still be syncing through the operations offline queue.
        return null;
    }
}
