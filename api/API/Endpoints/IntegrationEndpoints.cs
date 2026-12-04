using Pezvo.API.Application.DTOs.Common;

using System.Security.Cryptography;
using System.Text;
using Pezvo.API.Application.Interfaces;

namespace Pezvo.API.API.Endpoints;

/// <summary>Separate read-only export surface; integration keys never grant admin access.</summary>
public static class IntegrationEndpoints
{
    public static bool ValidKey(string? supplied, string? configuredHash)
    {
        if (string.IsNullOrWhiteSpace(supplied) || supplied.Length < 32 || configuredHash?.Length != 64) return false;
        try { return CryptographicOperations.FixedTimeEquals(SHA256.HashData(Encoding.UTF8.GetBytes(supplied)), Convert.FromHexString(configuredHash)); }
        catch (FormatException) { return false; }
    }
    public static void MapIntegrationEndpoints(this IEndpointRouteBuilder app)
    {
        var g=app.MapGroup("/api/integration/v1").WithTags("Read-only integration");
        g.AddEndpointFilter(async (ctx,next)=>{
            var config=ctx.HttpContext.RequestServices.GetRequiredService<IConfiguration>();
            if(!ValidKey(ctx.HttpContext.Request.Headers["X-Integration-Key"].ToString(),config["Integrations:Revora:KeySha256"])) return Results.Unauthorized();
            ctx.HttpContext.Response.Headers.CacheControl="no-store";
            return await next(ctx);
        });
        g.MapGet("/customers",async(int? page,int? pageSize,IAdminService svc)=>
            (await svc.GetCustomersAsync(Math.Max(page??1,1),Math.Clamp(pageSize??50,1,50),null)).ToResult());
        g.MapGet("/orders",async(int? page,int? pageSize,IAdminService svc)=>
            (await svc.GetOrdersAsync(Math.Max(page??1,1),Math.Clamp(pageSize??50,1,50),null,null,null,"all",null,null)).ToResult());
    }
}
