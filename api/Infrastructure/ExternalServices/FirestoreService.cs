namespace Pezvo.API.Infrastructure.ExternalServices;

using Google.Cloud.Firestore;
using Pezvo.API.Application.Interfaces;

public class FirestoreService : IFirestoreService
{
    private readonly FirestoreDb? _db;
    private readonly ILogger<FirestoreService> _logger;

    public FirestoreService(IConfiguration config, ILogger<FirestoreService> logger)
    {
        _logger = logger;
        try
        {
            var projectId = config["Firebase:ProjectId"];
            if (string.IsNullOrEmpty(projectId))
            {
                _logger.LogInformation(
                    "Firestore disabled - no Firebase:ProjectId configured");
                return;
            }

            // Firestore needs explicit credentials: either a service-account key
            // file (Firebase:ServiceAccountKeyPath) or Application Default
            // Credentials (GOOGLE_APPLICATION_CREDENTIALS). When neither is
            // present we skip initialization entirely so local/dev runs don't
            // attempt — and fail — credential discovery on every request.
            // Real-time features still work via SignalR (/hubs/notifications).
            var keyPath = config["Firebase:ServiceAccountKeyPath"];
            var adcPath =
                Environment.GetEnvironmentVariable("GOOGLE_APPLICATION_CREDENTIALS");

            if (!string.IsNullOrEmpty(keyPath) && File.Exists(keyPath))
            {
                _db = new FirestoreDbBuilder
                {
                    ProjectId = projectId,
                    CredentialsPath = keyPath,
                }.Build();
                _logger.LogInformation(
                    "Firestore initialized for project {ProjectId} (key file)",
                    projectId);
            }
            else if (!string.IsNullOrEmpty(adcPath) && File.Exists(adcPath))
            {
                _db = FirestoreDb.Create(projectId);
                _logger.LogInformation(
                    "Firestore initialized for project {ProjectId} (ADC)",
                    projectId);
            }
            else
            {
                _logger.LogInformation(
                    "Firestore disabled - no credentials found. Set "
                    + "Firebase:ServiceAccountKeyPath or "
                    + "GOOGLE_APPLICATION_CREDENTIALS to enable. Real-time "
                    + "features fall back to SignalR.");
            }
        }
        catch (Exception ex)
        {
            _logger.LogWarning(ex, "Firestore initialization failed - real-time features disabled");
        }
    }

    public async Task UpdateOrderStatusAsync(Guid orderId, string status, DateTime updatedAt)
    {
        if (_db == null) return;
        try
        {
            var docRef = _db.Collection("orders").Document(orderId.ToString());
            await docRef.SetAsync(new Dictionary<string, object>
            {
                ["status"] = status,
                ["updatedAt"] = updatedAt.ToString("o")
            }, SetOptions.MergeAll);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to update order {OrderId} in Firestore", orderId);
        }
    }

    public async Task WritePickupPhotosAsync(Guid orderId, List<string> photoUrls)
    {
        if (_db == null) return;
        try
        {
            var docRef = _db.Collection("orders").Document(orderId.ToString());
            await docRef.SetAsync(new Dictionary<string, object>
            {
                ["pickupPhotos"] = photoUrls,
                ["photoCount"] = photoUrls.Count,
                ["photosUpdatedAt"] = DateTime.UtcNow.ToString("o")
            }, SetOptions.MergeAll);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to write pickup photos for order {OrderId} to Firestore", orderId);
        }
    }

    public async Task UpdateRiderLocationAsync(Guid riderId, double lat, double lng)
    {
        if (_db == null) return;
        try
        {
            var docRef = _db.Collection("riders").Document(riderId.ToString());
            await docRef.SetAsync(new Dictionary<string, object>
            {
                ["lat"] = lat,
                ["lng"] = lng,
                ["updatedAt"] = DateTime.UtcNow.ToString("o")
            }, SetOptions.MergeAll);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to update rider {RiderId} location in Firestore", riderId);
        }
    }
}
