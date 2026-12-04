namespace Pezvo.API.Application.Interfaces;

public interface IAzureBlobService
{
    Task<string> UploadPhotoAsync(Stream fileStream, string fileName, string contentType, string folder);
    Task DeletePhotoAsync(string blobUrl);
    string GenerateSasUrl(string blobUrl, int expiryMinutes = 60);

    /// <summary>
    /// Upload arbitrary media (image or short video) with caller-supplied limits.
    /// Used for admin-managed banners; the photo path keeps its own stricter rules.
    /// </summary>
    Task<string> UploadMediaAsync(Stream fileStream, string fileName, string contentType, string folder, long maxBytes, IReadOnlySet<string> allowedContentTypes);

    /// <summary>True when the URL points at this service's own storage account.</summary>
    bool IsOwnBlobUrl(string? url);
}
