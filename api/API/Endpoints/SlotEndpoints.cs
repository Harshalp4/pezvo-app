namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;

public static class SlotEndpoints
{
    public static RouteGroupBuilder MapSlotEndpoints(this IEndpointRouteBuilder routes)
    {
        // Read-only availability: guests can pick a time before logging in.
        var group = routes.MapGroup("/api/slots").WithTags("Slots").AllowAnonymous();

        group.MapGet("/", async (DateOnly date, IOrderService orderService) =>
        {
            var result = await orderService.GetAvailableSlotsAsync(date);
            return result.ToResult();
        });

        return group;
    }
}
