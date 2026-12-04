namespace Pezvo.API.Domain.Enums;

public enum UserRole
{
    Customer = 0,
    Rider = 1,
    Admin = 2,
    FacilityStaff = 3,
    // Solo operator: one person who does BOTH the rider and facility jobs.
    // Appended (=4) so existing stored role ints are untouched. The JWT for an
    // Operator additionally emits "Rider" and "FacilityStaff" role claims, so
    // an Operator token satisfies RiderOnly / FacilityStaffOnly without any
    // policy change (see AuthService.GenerateJwt).
    Operator = 4
}
