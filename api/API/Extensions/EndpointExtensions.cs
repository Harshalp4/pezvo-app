namespace Pezvo.API.API.Extensions;

using Pezvo.API.API.Endpoints;

public static class EndpointExtensions
{
    public static WebApplication MapAllEndpoints(this WebApplication app)
    {
        app.MapAuthEndpoints();
        app.MapUserEndpoints();
        app.MapAddressEndpoints();
        app.MapServiceEndpoints();
        app.MapSlotEndpoints();
        app.MapOrderEndpoints();
        app.MapPaymentEndpoints();
        app.MapRiderEndpoints();
        app.MapFacilityEndpoints();
        app.MapGarmentEndpoints();
        app.MapAdminEndpoints();
        app.MapIntegrationEndpoints();
        app.MapAgentHqEndpoints();
        app.MapCoinsEndpoints();
        app.MapReferralEndpoints();
        app.MapNotificationEndpoints();
        app.MapHomeEndpoints();
        app.MapHealthEndpoints();
        app.MapPhotoEndpoints();
        app.MapAdminDiscountEndpoints();
        app.MapStoreEndpoints();
        app.MapAdminStoreEndpoints();
        app.MapConfigEndpoints();
        app.MapBrandEndpoints();
        app.MapAdminGarmentEndpoints();
        app.MapLookupEndpoints();
        app.MapDeliverySlotEndpoints();
        app.MapAttentionEndpoints();
        app.MapWelcomePopupEndpoints();
        app.MapAdminWelcomePopupEndpoints();
        app.MapServiceZoneEndpoints();
        app.MapAdminServiceZoneEndpoints();
        app.MapErrorLogEndpoints();
        app.MapAdminErrorLogEndpoints();
        app.MapRewardsEndpoints();
        app.MapWalletEndpoints();
        app.MapBannerEndpoints();
        app.MapAdminBannerEndpoints();
        app.MapOfferRibbonEndpoints();
        app.MapAdminOfferRibbonEndpoints();
        app.MapFestivalEndpoints();
        app.MapAdminOrderImportEndpoints();
        app.MapAdminPromoCodeEndpoints();
        app.MapAdminPriceOfferEndpoints();
        app.MapAdminGiftCardEndpoints();
        app.MapAdminConfigEndpoints();
        app.MapAdminRewardsEndpoints();
        app.MapPromoEndpoints();
        app.MapAdminNotificationEndpoints();
        app.MapAdminStaffEndpoints();
        app.MapLeadEndpoints();
        app.MapAdminLeadEndpoints();
        app.MapTestimonialEndpoints();
        app.MapAdminTestimonialEndpoints();
        app.MapAiEndpoints();
        app.MapAnalyticsEndpoints();
        app.MapAdminAnalyticsEndpoints();
        app.MapAdminInsightsEndpoints();
        app.MapMarketingEndpoints();
        app.MapAdminMarketingEndpoints();
        app.MapOrderControlEndpoints();

        return app;
    }
}
