namespace Pezvo.API.Application.DTOs.Common;

using System.Security.Claims;

public static class ResultExtensions
{
    public static IResult ToResult<T>(this Result<T> result)
    {
        if (result.IsSuccess)
            return Results.Ok(ApiResponse<T>.Ok(result.Value!));

        return result.StatusCode switch
        {
            401 => Results.Json(ApiResponse.Fail(result.Error!), statusCode: 401),
            403 => Results.Json(ApiResponse.Fail(result.Error!), statusCode: 403),
            404 => Results.NotFound(ApiResponse.Fail(result.Error!)),
            _ => Results.BadRequest(ApiResponse.Fail(result.Error!))
        };
    }

    public static Guid GetUserId(this ClaimsPrincipal user)
    {
        // Defence in depth: a properly configured pipeline rejects requests
        // without a valid JWT before they reach an endpoint, but if a route
        // is ever exposed without [Authorize] the previous behaviour was to
        // return Guid.Empty silently — which then matched no real user and
        // yielded empty results instead of an auth failure.
        var claim = user.FindFirst(ClaimTypes.NameIdentifier)?.Value;
        if (!Guid.TryParse(claim, out var id) || id == Guid.Empty)
            throw new UnauthorizedAccessException("Missing or invalid user identifier claim.");
        return id;
    }
}
