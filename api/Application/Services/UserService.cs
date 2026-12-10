namespace Pezvo.API.Application.Services;

using AutoMapper;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.Application.DTOs.Auth;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.User;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Domain.Entities;
using Pezvo.API.Domain.Enums;

public class UserService : IUserService
{
    private readonly IRepository<User> _userRepo;
    private readonly IRepository<Address> _addressRepo;
    private readonly IRepository<Order> _orderRepo;
    private readonly IRepository<StudentVerification> _verificationRepo;
    private readonly IMapper _mapper;

    public UserService(
        IRepository<User> userRepo,
        IRepository<Address> addressRepo,
        IRepository<Order> orderRepo,
        IRepository<StudentVerification> verificationRepo,
        IMapper mapper)
    {
        _userRepo = userRepo;
        _addressRepo = addressRepo;
        _orderRepo = orderRepo;
        _verificationRepo = verificationRepo;
        _mapper = mapper;
    }

    public async Task<Result<UserProfileDto>> GetProfileAsync(Guid userId)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<UserProfileDto>.NotFound("User not found");
        return Result<UserProfileDto>.Success(_mapper.Map<UserProfileDto>(user));
    }

    public async Task<Result<UserProfileDto>> UpdateProfileAsync(Guid userId, UpdateProfileRequest request)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<UserProfileDto>.NotFound("User not found");

        if (request.Name != null) user.Name = request.Name;
        if (request.Email != null) user.Email = request.Email;
        if (request.ProfilePhotoUrl != null) user.ProfilePhotoUrl = request.ProfilePhotoUrl;
        if (request.Gender != null) user.Gender = request.Gender;
        if (request.DateOfBirth != null) user.DateOfBirth = request.DateOfBirth;

        // Phone is collected during post-email-verify profile setup. It is stored
        // but not yet verified (WhatsApp verification is done later), hence
        // PhoneVerified = false. Reject if another account already owns the number.
        if (!string.IsNullOrWhiteSpace(request.Phone))
        {
            var phone = NormalizePhone(request.Phone);
            var conflict = await _userRepo.FirstOrDefaultAsync(u => u.Phone == phone && u.Id != userId);
            if (conflict != null)
                return Result<UserProfileDto>.Failure("This phone number is already in use");
            user.Phone = phone;
            user.PhoneVerified = false;
        }

        _userRepo.Update(user);
        await _userRepo.SaveChangesAsync();
        return Result<UserProfileDto>.Success(_mapper.Map<UserProfileDto>(user));
    }

    private static string NormalizePhone(string phone)
    {
        var digits = new string(phone.Where(char.IsDigit).ToArray());
        if (digits.Length == 10) digits = "91" + digits;
        return "+" + digits;
    }

    public async Task<Result<bool>> SubmitStudentVerificationAsync(Guid userId, StudentVerifyRequest request)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<bool>.NotFound("User not found");
        if (user.IsStudentVerified) return Result<bool>.Failure("You're already verified as a student.");

        var existing = await _verificationRepo.FirstOrDefaultAsync(v => v.UserId == userId && v.Status == Domain.Enums.VerificationStatus.Pending);
        if (existing != null) return Result<bool>.Failure("A verification request is already pending");

        await _verificationRepo.AddAsync(new StudentVerification
        {
            Id = Guid.NewGuid(),
            UserId = userId,
            IdPhotoUrl = request.IdPhotoUrl
        });
        await _verificationRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<StudentVerificationStatusDto>> GetStudentVerificationStatusAsync(Guid userId)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<StudentVerificationStatusDto>.NotFound("User not found");
        var latest = await _verificationRepo.Query()
            .Where(v => v.UserId == userId)
            .OrderByDescending(v => v.CreatedAt)
            .FirstOrDefaultAsync();
        return Result<StudentVerificationStatusDto>.Success(new StudentVerificationStatusDto(
            user.IsStudentVerified,
            latest?.Status.ToString() ?? "None",
            latest?.ReviewNote,
            latest?.CreatedAt));
    }

    public async Task<Result<SavingsDto>> GetSavingsAsync(Guid userId)
    {
        // Cancelled orders saved the customer nothing.
        var orders = await _orderRepo.Query()
            .Where(o => o.UserId == userId && o.Status != OrderStatus.Cancelled).ToListAsync();
        var coinSavings = orders.Sum(o => o.CoinDiscount);
        var studentSavings = orders.Sum(o => o.StudentDiscount);
        var adminSavings = orders.Sum(o => o.AdminDiscount);
        // Coupon/promo discounts count toward lifetime savings too.
        var couponSavings = orders.Sum(o => o.CouponDiscount);
        // Wallet money spent on orders (welcome bonus etc.) is a saving too.
        var walletSavings = orders.Sum(o => o.WalletDiscount);
        // Count every non-cancelled order so the home strip reflects the
        // customer's total lifetime order count, matching what they see in
        // My Orders. (Cancelled orders shouldn't count toward the tally.)
        var orderCount = orders.Count(o => o.Status != OrderStatus.Cancelled);
        return Result<SavingsDto>.Success(new SavingsDto(
            coinSavings + studentSavings + adminSavings + couponSavings + walletSavings,
            coinSavings,
            studentSavings,
            adminSavings,
            orderCount));
    }

    public async Task<Result<bool>> UpdateFcmTokenAsync(Guid userId, string token)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<bool>.NotFound("User not found");

        user.FcmToken = token;
        user.FcmTokenUpdatedAt = DateTime.UtcNow;
        _userRepo.Update(user);
        await _userRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<List<AddressDto>>> GetAddressesAsync(Guid userId)
    {
        var addresses = await _addressRepo.Query()
            .Where(a => a.UserId == userId)
            .OrderByDescending(a => a.IsDefault)
            .ThenByDescending(a => a.CreatedAt)
            .ToListAsync();
        return Result<List<AddressDto>>.Success(addresses.Select(a => _mapper.Map<AddressDto>(a)).ToList());
    }

    public async Task<Result<AddressDto>> CreateAddressAsync(Guid userId, CreateAddressRequest request)
    {
        if (request.IsDefault)
        {
            var existing = await _addressRepo.FindAsync(a => a.UserId == userId && a.IsDefault);
            foreach (var addr in existing)
            {
                addr.IsDefault = false;
                _addressRepo.Update(addr);
            }
        }

        var address = _mapper.Map<Address>(request);
        address.FlatNumber = NullIfBlank(address.FlatNumber);
        address.Wing = NullIfBlank(address.Wing);
        address.BuildingName = NullIfBlank(address.BuildingName);
        if (address.Lat == 0 && address.Lng == 0 && request.Latitude.HasValue && request.Longitude.HasValue)
        {
            address.Lat = request.Latitude.Value;
            address.Lng = request.Longitude.Value;
        }
        address.Id = Guid.NewGuid();
        address.UserId = userId;

        await _addressRepo.AddAsync(address);
        await _addressRepo.SaveChangesAsync();
        return Result<AddressDto>.Success(_mapper.Map<AddressDto>(address));
    }

    public async Task<Result<AddressDto>> UpdateAddressAsync(Guid userId, Guid addressId, UpdateAddressRequest request)
    {
        var address = await _addressRepo.FirstOrDefaultAsync(a => a.Id == addressId && a.UserId == userId);
        if (address == null) return Result<AddressDto>.NotFound("Address not found");

        if (request.Label != null) address.Label = request.Label;
        if (request.AddressLine1 != null) address.AddressLine1 = request.AddressLine1;
        if (request.AddressLine2 != null) address.AddressLine2 = request.AddressLine2;
        // Empty string clears the field; null leaves it unchanged.
        if (request.FlatNumber != null) address.FlatNumber = NullIfBlank(request.FlatNumber);
        if (request.Wing != null) address.Wing = NullIfBlank(request.Wing);
        if (request.BuildingName != null) address.BuildingName = NullIfBlank(request.BuildingName);
        if (request.City != null) address.City = request.City;
        if (request.Pincode != null) address.Pincode = request.Pincode;
        if (request.Lat.HasValue) address.Lat = request.Lat.Value;
        else if (request.Latitude.HasValue) address.Lat = request.Latitude.Value;
        if (request.Lng.HasValue) address.Lng = request.Lng.Value;
        else if (request.Longitude.HasValue) address.Lng = request.Longitude.Value;

        _addressRepo.Update(address);
        await _addressRepo.SaveChangesAsync();
        return Result<AddressDto>.Success(_mapper.Map<AddressDto>(address));
    }

    public async Task<Result<bool>> DeleteAddressAsync(Guid userId, Guid addressId)
    {
        var address = await _addressRepo.FirstOrDefaultAsync(a => a.Id == addressId && a.UserId == userId);
        if (address == null) return Result<bool>.NotFound("Address not found");

        address.IsDeleted = true;
        _addressRepo.Update(address);
        await _addressRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> SetDefaultAddressAsync(Guid userId, Guid addressId)
    {
        var addresses = await _addressRepo.FindAsync(a => a.UserId == userId);
        foreach (var addr in addresses)
        {
            addr.IsDefault = addr.Id == addressId;
            _addressRepo.Update(addr);
        }
        await _addressRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    public async Task<Result<bool>> DeleteAccountAsync(Guid userId)
    {
        var user = await _userRepo.GetByIdAsync(userId);
        if (user == null) return Result<bool>.NotFound("User not found");

        // Deletion is blocked while any order is still in flight — otherwise
        // riders/facility would be working an order whose owner no longer
        // exists. Delivered/Cancelled orders don't block. The message must be
        // user-readable (App Store 5.1.1(v) in-app deletion), never a 500.
        var activeStatuses = new[]
        {
            OrderStatus.Pending,
            OrderStatus.Confirmed,
            OrderStatus.RiderAssigned,
            OrderStatus.PickupInProgress,
            OrderStatus.PickedUp,
            OrderStatus.InProcess,
            OrderStatus.ReadyForDelivery,
            OrderStatus.OutForDelivery,
        };
        var hasActiveOrder = await _orderRepo.Query()
            .AnyAsync(o => o.UserId == userId && activeStatuses.Contains(o.Status));
        if (hasActiveOrder)
            return Result<bool>.Failure(
                "You have an active order. Please wait for it to complete or cancel it before deleting your account.");

        // Scrub + soft-delete personal addresses (they contain PII).
        var addresses = await _addressRepo.FindAsync(a => a.UserId == userId);
        foreach (var address in addresses)
        {
            address.AddressLine1 = string.Empty;
            address.AddressLine2 = null;
            address.City = string.Empty;
            address.Pincode = string.Empty;
            address.Label = string.Empty;
            address.IsDeleted = true;
            _addressRepo.Update(address);
        }

        // Student ID photos are personal documents: drop the links.
        var verifications = await _verificationRepo.FindAsync(v => v.UserId == userId);
        foreach (var v in verifications)
        {
            v.IdPhotoUrl = string.Empty;
            _verificationRepo.Update(v);
        }

        // Permanently anonymise the account: scrub every personal identifier,
        // free the phone number for future sign-ups, and deactivate so the user
        // can no longer log in. Order/payment records remain (anonymised) for
        // financial and legal purposes. This is an irreversible deletion of the
        // person's data — not a temporary disable.
        // Phone is varchar(15) + unique. A guid-derived token fits the limit,
        // frees the original number for re-registration, and won't collide.
        user.Phone = "del_" + user.Id.ToString("N")[..11];
        // FirebaseUid is also unique and derived from the phone (msg91_<phone>).
        // Scrub it too, otherwise signing up again with the same number collides
        // on FirebaseUid and fails.
        user.FirebaseUid = "del_" + user.Id.ToString("N");
        user.Name = null;
        user.Email = null;
        user.ProfilePhotoUrl = null;
        user.Gender = null;
        user.DateOfBirth = null;
        user.FcmToken = null;
        user.FcmTokenUpdatedAt = null;
        user.IsActive = false;
        _userRepo.Update(user);

        await _userRepo.SaveChangesAsync();
        return Result<bool>.Success(true);
    }

    private static string? NullIfBlank(string? v) =>
        string.IsNullOrWhiteSpace(v) ? null : v.Trim();
}
