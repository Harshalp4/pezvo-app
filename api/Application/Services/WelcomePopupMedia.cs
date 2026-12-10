namespace Pezvo.API.Application.Services;

using System.Text.RegularExpressions;

/// <summary>
/// Picture / video / YouTube shown at the top of the welcome popup.
/// Config keys (all optional, admin-editable):
///   welcome_popup_media_type   image | video | youtube | none
///                              (blank = image when welcome_popup_image_url is set, else none)
///   welcome_popup_image_url    picture (also the cover for video / YouTube)
///   welcome_popup_video_url    MP4 / WebM, played muted on a loop
///   welcome_popup_youtube_url  any YouTube link (watch?v=, youtu.be/, shorts/, embed/)
/// A type whose media is missing or invalid falls back to the picture, then to
/// none (emoji), so the popup never shows an empty box.
/// </summary>
public static partial class WelcomePopupMedia
{
    public const string Image = "image";
    public const string Video = "video";
    public const string YouTube = "youtube";
    public const string None = "none";

    public record Result(
        string MediaType,
        string ImageUrl,
        string VideoUrl,
        string YoutubeUrl,
        string YoutubeId,
        string YoutubeThumbnailUrl)
    {
        /// <summary>
        /// What older app builds (which only know imageUrl) should show: the
        /// picture, or the YouTube thumbnail when no cover picture was given.
        /// Empty for "none" so older apps show the emoji too.
        /// </summary>
        public string LegacyImageUrl => MediaType switch
        {
            None => "",
            YouTube when ImageUrl.Length == 0 => YoutubeThumbnailUrl,
            _ => ImageUrl,
        };
    }

    public static Result Resolve(string? mediaType, string? imageUrl, string? videoUrl, string? youtubeUrl)
    {
        var image = (imageUrl ?? "").Trim();
        var video = (videoUrl ?? "").Trim();
        var youtube = (youtubeUrl ?? "").Trim();
        var ytId = ParseYouTubeId(youtube) ?? "";
        var type = (mediaType ?? "").Trim().ToLowerInvariant();

        var fallback = image.Length > 0 ? Image : None;
        var resolved = type switch
        {
            Image => fallback,
            Video => video.Length > 0 ? Video : fallback,
            YouTube => ytId.Length > 0 ? YouTube : fallback,
            None => None,
            _ => fallback, // blank / unknown: old behaviour
        };

        return new Result(
            resolved,
            resolved == None ? "" : image,
            resolved == Video ? video : "",
            resolved == YouTube ? youtube : "",
            resolved == YouTube ? ytId : "",
            resolved == YouTube ? ThumbnailUrl(ytId) : "");
    }

    public static string ThumbnailUrl(string youtubeId) =>
        youtubeId.Length == 0 ? "" : $"https://img.youtube.com/vi/{youtubeId}/hqdefault.jpg";

    [GeneratedRegex("^[A-Za-z0-9_-]{11}$")]
    private static partial Regex IdPattern();

    /// <summary>
    /// The 11-character video id from any common YouTube link, or a bare id.
    /// Null when the text is not a YouTube video link.
    /// </summary>
    public static string? ParseYouTubeId(string? input)
    {
        var s = (input ?? "").Trim();
        if (s.Length == 0) return null;
        if (IdPattern().IsMatch(s)) return s;

        if (!s.Contains("://", StringComparison.Ordinal)) s = "https://" + s;
        if (!Uri.TryCreate(s, UriKind.Absolute, out var uri)) return null;
        if (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps) return null;

        var host = uri.Host.ToLowerInvariant();
        if (host.StartsWith("www.", StringComparison.Ordinal)) host = host[4..];
        var segments = uri.AbsolutePath.Split('/', StringSplitOptions.RemoveEmptyEntries);

        string? candidate = null;
        if (host == "youtu.be")
        {
            candidate = segments.FirstOrDefault();
        }
        else if (host is "youtube.com" or "m.youtube.com" or "music.youtube.com"
                 or "youtube-nocookie.com")
        {
            if (segments.Length >= 1 && segments[0] == "watch")
                candidate = QueryValue(uri.Query, "v");
            else if (segments.Length >= 2 && segments[0] is "shorts" or "embed" or "live" or "v" or "e")
                candidate = segments[1];
        }

        return candidate != null && IdPattern().IsMatch(candidate) ? candidate : null;
    }

    private static string? QueryValue(string query, string key)
    {
        foreach (var part in query.TrimStart('?').Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var eq = part.IndexOf('=');
            if (eq <= 0) continue;
            if (part[..eq] == key) return Uri.UnescapeDataString(part[(eq + 1)..]);
        }
        return null;
    }
}
