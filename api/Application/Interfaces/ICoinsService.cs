namespace Pezvo.API.Application.Interfaces;

using Pezvo.API.Application.DTOs.Coins;
using Pezvo.API.Application.DTOs.Common;

public interface ICoinsService
{
    Task<Result<BalanceDto>> GetBalanceAsync(Guid userId);
    Task<Result<PaginatedResponse<LedgerEntryDto>>> GetHistoryAsync(Guid userId, int page, int pageSize);
}
