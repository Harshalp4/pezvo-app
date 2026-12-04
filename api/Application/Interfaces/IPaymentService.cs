namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Common;

public interface IPaymentService
{
    Task<Result<bool>> HandleWebhookAsync(string payload, string signature);
}
