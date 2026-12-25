namespace Pezvo.API.Application.Mappings;

using AutoMapper;
using Pezvo.API.Application.DTOs.Auth;
using Pezvo.API.Application.DTOs.Coins;
using Pezvo.API.Application.DTOs.Notification;
using Pezvo.API.Application.DTOs.Order;
using Pezvo.API.Application.DTOs.Referral;
using Pezvo.API.Application.DTOs.Rider;
using Pezvo.API.Application.DTOs.Service;
using Pezvo.API.Application.DTOs.Store;
using Pezvo.API.Application.DTOs.User;
using Pezvo.API.Domain.Entities;

public class MappingProfile : Profile
{
    public MappingProfile()
    {
        CreateMap<User, UserProfileDto>()
            .ForCtorParam("Role", opt => opt.MapFrom(src => src.Role.ToString()));

        CreateMap<Address, AddressDto>();
        CreateMap<CreateAddressRequest, Address>();

        // ServiceDto is built by ServiceCatalogMapper (care levels).
        CreateMap<ServiceTreatment, ServiceTreatmentDto>();

        CreateMap<Order, OrderDto>()
            .ForCtorParam("Status", opt => opt.MapFrom(src => src.Status.ToString()))
            .ForCtorParam("PaymentStatus", opt => opt.MapFrom(src => src.PaymentStatus.ToString()))
            .ForCtorParam("PickupSlotDisplay", opt => opt.MapFrom(src =>
                src.PickupSlot != null && src.PickupDate.HasValue
                    ? $"{src.PickupDate.Value:yyyy-MM-dd} {src.PickupSlot.StartTime:HH:mm}-{src.PickupSlot.EndTime:HH:mm}"
                    : null))
            .ForCtorParam("AppliedCouponCode", opt => opt.MapFrom(src =>
                src.Coupon != null ? src.Coupon.Code : src.AppliedPromoCode))
            .ForCtorParam("DeliverySlotDisplay", opt => opt.MapFrom(src =>
                src.DeliverySlot != null && src.DeliveryDate.HasValue
                    ? Pezvo.API.Application.Services.DeliverySlots.DeliverySlotService.SlotTimes(src.DeliverySlot)
                    : null));

        CreateMap<Order, OrderDetailDto>()
            .ForCtorParam("Status", opt => opt.MapFrom(src => src.Status.ToString()))
            .ForCtorParam("PaymentStatus", opt => opt.MapFrom(src => src.PaymentStatus.ToString()))
            .ForCtorParam("FacilityInfo", opt => opt.MapFrom(src =>
                src.AssignedStore != null
                    ? new FacilityInfoDto(src.AssignedStore.Name,
                        src.AssignedStore.AddressLine1 + (src.AssignedStore.AddressLine2 != null ? ", " + src.AssignedStore.AddressLine2 : ""),
                        src.AssignedStore.Phone, src.AssignedStore.GoogleMapsUrl)
                    : null))
            // Only expose the plaintext delivery OTP while the order is
            // actually out-for-delivery. In every other state the mapper
            // returns null so the customer UI never has to decide whether
            // to show a stale OTP.
            .ForCtorParam("DeliveryOtp", opt => opt.MapFrom(src =>
                src.Status == Domain.Enums.OrderStatus.OutForDelivery
                    ? src.DeliveryOtp
                    : null))
            .ForCtorParam("PickupOtp", opt => opt.MapFrom(src =>
                src.Status == Domain.Enums.OrderStatus.PickupInProgress
                    ? src.PickupOtp
                    : null))
            // Personal coupon or campaign promo code (PEZVO20, banners…).
            .ForCtorParam("AppliedCouponCode", opt => opt.MapFrom(src =>
                src.Coupon != null ? src.Coupon.Code : src.AppliedPromoCode))
            .ForCtorParam("PaymentMethod", opt => opt.MapFrom(src =>
                src.PaymentMethod.HasValue ? src.PaymentMethod.Value.ToString().ToLower() : null))
            // The booked slot with its real date and golden-hour flag.
            .ForCtorParam("PickupSlot", opt => opt.MapFrom(src =>
                src.PickupSlot == null
                    ? null
                    : new SlotDto(src.PickupSlot.Id, src.PickupDate, src.PickupSlot.StartTime,
                        src.PickupSlot.EndTime, src.PickupSlot.MaxOrders,
                        src.IsGoldenHour, src.GoldenHourCoins, src.GoldenHourRupees)))
            .ForCtorParam("DeliverySlot", opt => opt.MapFrom(src =>
                src.DeliverySlot == null || !src.DeliveryDate.HasValue
                    ? null
                    : new SlotDto(src.DeliverySlot.Id, src.DeliveryDate, src.DeliverySlot.StartTime,
                        src.DeliverySlot.EndTime, src.DeliverySlot.MaxOrders, false, 0, 0m)))
            .ForCtorParam("CanChangeDeliverySlot", opt => opt.MapFrom(src =>
                Pezvo.API.Application.Services.DeliverySlots.DeliverySlotService.CustomerCanChange(src.Status)))
            .ForCtorParam("GarmentsReceivedAt", opt => opt.MapFrom(src => src.GarmentsReceivedNotifiedAt))
            // Filled by CustomerOrderExtras where the customer needs them.
            .ForCtorParam("EarliestDeliveryDate", opt => opt.MapFrom(_ => (DateOnly?)null))
            .ForCtorParam("PromisedBy", opt => opt.MapFrom(_ => (DateTime?)null))
            .ForCtorParam("GarmentsReceivedCount", opt => opt.MapFrom(_ => (int?)null))
            .ForCtorParam("Garments", opt => opt.MapFrom(_ => (List<CustomerGarmentDto>?)null));

        CreateMap<OrderItem, OrderItemDto>()
            .ForCtorParam("CareLevelName", opt => opt.MapFrom(src =>
                Pezvo.API.Application.Services.DeliverySlots.CustomerOrderExtras.LevelName(src.CareLevelCode)))
            .ForCtorParam("CarePromise", opt => opt.MapFrom(_ => (string?)null));

        // Slots are date-less templates so neither Date nor Available can be
        // computed from the entity alone — callers (OrderService /
        // OrderDetailDto mapping) supply them by hand.
        CreateMap<PickupSlot, SlotDto>()
            .ForCtorParam("Date", opt => opt.MapFrom(_ => (DateOnly?)null))
            .ForCtorParam("Available", opt => opt.MapFrom(src => src.MaxOrders))
            .ForCtorParam("IsGoldenHour", opt => opt.MapFrom(_ => false))
            .ForCtorParam("GoldenHourCoins", opt => opt.MapFrom(_ => 0))
            .ForCtorParam("GoldenHourRupees", opt => opt.MapFrom(_ => 0m));

        CreateMap<OrderAssignment, AssignmentDto>()
            .ForCtorParam("RiderName", opt => opt.MapFrom(src => src.Rider.User.Name))
            .ForCtorParam("Type", opt => opt.MapFrom(src => src.Type.ToString()))
            .ForCtorParam("Status", opt => opt.MapFrom(src => src.Status.ToString()));

        CreateMap<Rider, RiderDto>()
            .ForCtorParam("Name", opt => opt.MapFrom(src => src.User.Name))
            .ForCtorParam("Phone", opt => opt.MapFrom(src => src.User.Phone));

        CreateMap<CoinsLedger, LedgerEntryDto>()
            .ForCtorParam("Type", opt => opt.MapFrom(src => src.Type.ToString()))
            .ForCtorParam("OrderNumber", opt => opt.MapFrom(src => src.Order != null ? src.Order.OrderNumber : null));

        CreateMap<Referral, ReferralHistoryDto>()
            .ForCtorParam("ReferredUserName", opt => opt.MapFrom(src => src.ReferredUser.Name))
            .ForCtorParam("Status", opt => opt.MapFrom(src => src.Status.ToString()));

        CreateMap<Domain.Entities.Notification, NotificationDto>()
            .ForCtorParam("Type", opt => opt.MapFrom(src => src.Type.ToString()));
    }
}
