namespace Pezvo.API.Infrastructure.ExternalServices;

using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;
using Azure.Storage.Sas;
using Pezvo.API.Application.Interfaces;

public class AzureBlobService : IAzureBlobService
{
    private readonly BlobContainerClient? _containerClient;
    private readonly ILogger<AzureBlobService> _logger;
    private static readonly HashSet<string> AllowedContentTypes = new() { "image/jpeg", "image/png", "image/webp" };
    private const long MaxFileSizeBytes = 5 * 1024 * 1024; // 5MB

    public AzureBlobService(IConfiguration config, ILogger<AzureBlobService> logger)
    {
        _logger = logger;
        var connectionString = config["AzureStorage:ConnectionString"];
        var containerName = config["AzureStorage:ContainerName"] ?? "pezvo";

        if (string.IsNullOrWhiteSpace(connectionString) || connectionString.StartsWith("SET_VIA_ENV"))
        {
            _logger.LogWarning("AzureStorage:ConnectionString is not configured; photo uploads are disabled.");
            return;
        }

        var blobServiceClient = new BlobServiceClient(connectionString);
        _containerClient = blobServiceClient.GetBlobContainerClient(containerName);
    }

    public async Task<string> UploadPhotoAsync(Stream fileStream, string fileName, string contentType, string folder)
    {
        if (_containerClient == null)
            throw new InvalidOperationException("Azure Blob Storage is not configured");

        if (!AllowedContentTypes.Contains(contentType))
            throw new ArgumentException($"Content type '{contentType}' not allowed. Allowed: jpeg, png, webp");

        if (fileStream.Length > MaxFileSizeBytes)
            throw new ArgumentException($"File exceeds maximum size of 5MB");

        await _containerClient.CreateIfNotExistsAsync(PublicAccessType.None);

        var blobName = $"{folder}{Guid.NewGuid()}_{fileName}";
        var blobClient = _containerClient.GetBlobClient(blobName);

        var headers = new BlobHttpHeaders { ContentType = contentType };
        await blobClient.UploadAsync(fileStream, new BlobUploadOptions { HttpHeaders = headers });

        _logger.LogInformation("Uploaded blob: {BlobName}", blobName);
        return blobClient.Uri.ToString();
    }

    public async Task<string> UploadMediaAsync(Stream fileStream, string fileName, string contentType, string folder, long maxBytes, IReadOnlySet<string> allowedContentTypes)
    {
        if (_containerClient == null)
            throw new InvalidOperationException("Azure Blob Storage is not configured");

        if (!allowedContentTypes.Contains(contentType))
            throw new ArgumentException($"Content type '{contentType}' not allowed");

        if (fileStream.Length > maxBytes)
            throw new ArgumentException($"File exceeds maximum size of {maxBytes / 1024 / 1024}MB");

        await _containerClient.CreateIfNotExistsAsync(PublicAccessType.None);

        var safeName = string.Concat(Path.GetFileName(fileName).Where(c => char.IsLetterOrDigit(c) || c is '.' or '-' or '_'));
        if (string.IsNullOrWhiteSpace(safeName)) safeName = "media";
        var blobName = $"{folder}{Guid.NewGuid():N}_{safeName}";
        var blobClient = _containerClient.GetBlobClient(blobName);

        var headers = new BlobHttpHeaders { ContentType = contentType, CacheControl = "public, max-age=86400" };
        await blobClient.UploadAsync(fileStream, new BlobUploadOptions { HttpHeaders = headers });

        _logger.LogInformation("Uploaded media blob: {BlobName}", blobName);
        return blobClient.Uri.ToString();
    }

    public bool IsOwnBlobUrl(string? url)
    {
        if (_containerClient == null || string.IsNullOrWhiteSpace(url)) return false;
        return Uri.TryCreate(url, UriKind.Absolute, out var uri)
            && string.Equals(uri.Host, _containerClient.Uri.Host, StringComparison.OrdinalIgnoreCase);
    }

    public async Task DeletePhotoAsync(string blobUrl)
    {
        if (_containerClient == null) return;

        try
        {
            var uri = new Uri(blobUrl);
            var blobName = BlobNameFromUrl(uri);
            var blobClient = _containerClient.GetBlobClient(blobName);
            await blobClient.DeleteIfExistsAsync();
            _logger.LogInformation("Deleted blob: {BlobName}", blobName);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to delete blob: {BlobUrl}", blobUrl);
        }
    }

    public string GenerateSasUrl(string blobUrl, int expiryMinutes = 60)
    {
        if (_containerClient == null)
            return blobUrl;

        try
        {
            var uri = new Uri(blobUrl);
            var blobName = BlobNameFromUrl(uri);
            var blobClient = _containerClient.GetBlobClient(blobName);

            if (!blobClient.CanGenerateSasUri)
                return blobUrl;

            var sasBuilder = new BlobSasBuilder
            {
                BlobContainerName = _containerClient.Name,
                BlobName = blobName,
                Resource = "b",
                ExpiresOn = DateTimeOffset.UtcNow.AddMinutes(expiryMinutes)
            };
            sasBuilder.SetPermissions(BlobSasPermissions.Read);

            return blobClient.GenerateSasUri(sasBuilder).ToString();
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to generate SAS URL for {BlobUrl}", blobUrl);
            return blobUrl;
        }
    }

    /// <summary>
    /// Blob name inside the container from a blob URL
    /// (https://acct.blob.core.windows.net/container/folder/sub/file.png ->
    /// folder/sub/file.png). Uri.Segments keep their trailing "/", so they are
    /// concatenated, not joined with another "/" (that made "folder//file",
    /// which storage answers with 404).
    /// </summary>
    public static string BlobNameFromUrl(Uri uri) =>
        Uri.UnescapeDataString(string.Concat(uri.Segments.Skip(2))).TrimStart('/');
}
