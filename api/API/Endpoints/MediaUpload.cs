namespace Pezvo.API.API.Endpoints;

using Pezvo.API.Application.DTOs.Admin;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.Processing;

/// <summary>
/// Shared admin media upload (banners, welcome popup). Form fields: file, kind.
/// Images (JPG/PNG/WebP) are resized to BannerPolicy.MaxImageWidth; videos
/// (MP4/WebM) are stored as-is. Same limits everywhere (BannerPolicy).
/// The response carries the stored URL (save this) and a signed PreviewUrl
/// the admin browser can actually load (storage is private).
/// </summary>
public static class MediaUpload
{
    public static readonly IReadOnlySet<string> BannerKinds = new HashSet<string> { "image", "wide", "video" };
    public static readonly IReadOnlySet<string> PictureOrVideoKinds = new HashSet<string> { "image", "video" };
    public static readonly IReadOnlySet<string> LogoKinds = new HashSet<string> { "image" };

    public static async Task<IResult> HandleAsync(
        HttpRequest request, IAzureBlobService blob, ILogger log, string folder, IReadOnlySet<string> kinds)
    {
        if (!request.HasFormContentType)
            return Results.BadRequest(ApiResponse.Fail("Expected multipart form data"));
        var form = await request.ReadFormAsync();
        var file = form.Files.GetFile("file");
        var kind = (form["kind"].FirstOrDefault() ?? "image").Trim().ToLowerInvariant();
        if (file == null || file.Length == 0)
            return Results.BadRequest(ApiResponse.Fail("Choose a file to upload"));
        if (!kinds.Contains(kind))
            return Results.BadRequest(ApiResponse.Fail($"kind must be {string.Join(", ", kinds)}"));

        var contentType = (file.ContentType ?? string.Empty).ToLowerInvariant();

        if (kind == "video")
        {
            if (!BannerPolicy.VideoContentTypes.Contains(contentType))
                return Results.BadRequest(ApiResponse.Fail("Video must be MP4 or WebM"));
            if (file.Length > BannerPolicy.MaxVideoBytes)
                return Results.BadRequest(ApiResponse.Fail($"Video must be under {BannerPolicy.MaxVideoBytes / 1024 / 1024} MB. Keep clips to about 6 seconds, silent."));
            using var stream = file.OpenReadStream();
            var url = await blob.UploadMediaAsync(stream, file.FileName, contentType, folder, BannerPolicy.MaxVideoBytes, BannerPolicy.VideoContentTypes);
            log.LogInformation("Media uploaded to {Folder} ({Kind}, {Bytes} bytes)", folder, kind, file.Length);
            return Results.Ok(ApiResponse<BannerUploadResponse>.Ok(
                new BannerUploadResponse(url, kind, contentType, file.Length, null, null, AdminBannerEndpoints.Sign(url, blob))));
        }

        if (!BannerPolicy.ImageContentTypes.Contains(contentType))
            return Results.BadRequest(ApiResponse.Fail("Image must be JPG, PNG or WebP"));
        if (file.Length > BannerPolicy.MaxImageBytes)
            return Results.BadRequest(ApiResponse.Fail($"Image must be under {BannerPolicy.MaxImageBytes / 1024 / 1024} MB. Aim for 300 KB."));

        using var input = file.OpenReadStream();
        using var image = await Image.LoadAsync(input);
        if (image.Width > BannerPolicy.MaxImageWidth)
        {
            var ratio = (double)BannerPolicy.MaxImageWidth / image.Width;
            image.Mutate(x => x.Resize(BannerPolicy.MaxImageWidth, (int)Math.Round(image.Height * ratio)));
        }
        using var output = new MemoryStream();
        var format = image.Metadata.DecodedImageFormat ?? SixLabors.ImageSharp.Formats.Jpeg.JpegFormat.Instance;
        await image.SaveAsync(output, format);
        output.Position = 0;
        var outType = format.DefaultMimeType;
        var name = Path.ChangeExtension(file.FileName, format.FileExtensions.First());
        var imageUrl = await blob.UploadMediaAsync(output, name, outType, folder, BannerPolicy.MaxImageBytes * 2, BannerPolicy.ImageContentTypes);
        log.LogInformation("Media uploaded to {Folder} ({Kind}, {Bytes} bytes)", folder, kind, output.Length);
        return Results.Ok(ApiResponse<BannerUploadResponse>.Ok(new BannerUploadResponse(
            imageUrl, kind, outType, output.Length, image.Width, image.Height, AdminBannerEndpoints.Sign(imageUrl, blob))));
    }
}
