namespace Pezvo.API.Tests;

using Pezvo.API.API.Endpoints;
using Pezvo.API.Application.Services;

/// <summary>Welcome popup picture / video / YouTube: pure, no database.</summary>
public class WelcomePopupMediaTests
{
    [Theory]
    [InlineData("https://www.youtube.com/watch?v=dQw4w9WgXcQ")]
    [InlineData("https://youtube.com/watch?feature=share&v=dQw4w9WgXcQ&t=42s")]
    [InlineData("youtube.com/watch?v=dQw4w9WgXcQ")]
    [InlineData("https://m.youtube.com/watch?v=dQw4w9WgXcQ")]
    [InlineData("https://youtu.be/dQw4w9WgXcQ")]
    [InlineData("https://youtu.be/dQw4w9WgXcQ?si=abc123")]
    [InlineData("https://www.youtube.com/shorts/dQw4w9WgXcQ")]
    [InlineData("https://youtube.com/shorts/dQw4w9WgXcQ?feature=share")]
    [InlineData("https://www.youtube.com/embed/dQw4w9WgXcQ?autoplay=1")]
    [InlineData("https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ")]
    [InlineData("https://www.youtube.com/live/dQw4w9WgXcQ")]
    [InlineData("  dQw4w9WgXcQ  ")]
    public void YouTube_id_parsed_from_common_links(string link)
    {
        Assert.Equal("dQw4w9WgXcQ", WelcomePopupMedia.ParseYouTubeId(link));
    }

    [Theory]
    [InlineData("")]
    [InlineData(null)]
    [InlineData("https://vimeo.com/123456789")]
    [InlineData("https://www.youtube.com/")]
    [InlineData("https://www.youtube.com/watch?v=short")]
    [InlineData("https://www.youtube.com/channel/UC1234567890")]
    [InlineData("https://notyoutube.com/watch?v=dQw4w9WgXcQ")]
    [InlineData("javascript:alert(1)")]
    [InlineData("hello world")]
    public void Non_youtube_links_rejected(string? link)
    {
        Assert.Null(WelcomePopupMedia.ParseYouTubeId(link));
    }

    [Fact]
    public void Blank_type_keeps_old_behaviour()
    {
        var withImage = WelcomePopupMedia.Resolve("", "https://x/pic.jpg", "", "");
        Assert.Equal("image", withImage.MediaType);
        Assert.Equal("https://x/pic.jpg", withImage.LegacyImageUrl);

        var nothing = WelcomePopupMedia.Resolve(null, "", null, null);
        Assert.Equal("none", nothing.MediaType);
        Assert.Equal("", nothing.LegacyImageUrl);
    }

    [Fact]
    public void Video_type_returns_video_and_cover()
    {
        var m = WelcomePopupMedia.Resolve("video", "https://x/cover.jpg", "https://x/clip.mp4", "https://youtu.be/dQw4w9WgXcQ");
        Assert.Equal("video", m.MediaType);
        Assert.Equal("https://x/clip.mp4", m.VideoUrl);
        Assert.Equal("https://x/cover.jpg", m.ImageUrl);
        Assert.Equal("https://x/cover.jpg", m.LegacyImageUrl);
        Assert.Equal("", m.YoutubeId); // other types' media not leaked
    }

    [Fact]
    public void Video_without_url_falls_back_to_picture_then_none()
    {
        Assert.Equal("image", WelcomePopupMedia.Resolve("video", "https://x/p.jpg", "", "").MediaType);
        Assert.Equal("none", WelcomePopupMedia.Resolve("video", "", "  ", "").MediaType);
    }

    [Fact]
    public void YouTube_type_gives_id_thumbnail_and_legacy_thumbnail()
    {
        var m = WelcomePopupMedia.Resolve("YouTube", "", "https://x/clip.mp4", "https://youtu.be/dQw4w9WgXcQ");
        Assert.Equal("youtube", m.MediaType);
        Assert.Equal("dQw4w9WgXcQ", m.YoutubeId);
        Assert.Equal("https://img.youtube.com/vi/dQw4w9WgXcQ/hqdefault.jpg", m.YoutubeThumbnailUrl);
        Assert.Equal(m.YoutubeThumbnailUrl, m.LegacyImageUrl); // old apps show the thumbnail
        Assert.Equal("", m.VideoUrl);

        var withCover = WelcomePopupMedia.Resolve("youtube", "https://x/cover.jpg", "", "https://youtu.be/dQw4w9WgXcQ");
        Assert.Equal("https://x/cover.jpg", withCover.LegacyImageUrl);
    }

    [Fact]
    public void Invalid_youtube_link_falls_back()
    {
        Assert.Equal("none", WelcomePopupMedia.Resolve("youtube", "", "", "https://vimeo.com/1").MediaType);
        Assert.Equal("image", WelcomePopupMedia.Resolve("youtube", "https://x/p.jpg", "", "nope").MediaType);
    }

    [Fact]
    public void None_hides_picture_even_for_old_apps()
    {
        var m = WelcomePopupMedia.Resolve("none", "https://x/p.jpg", "https://x/v.mp4", "https://youtu.be/dQw4w9WgXcQ");
        Assert.Equal("none", m.MediaType);
        Assert.Equal("", m.LegacyImageUrl);
        Assert.Equal("", m.ImageUrl);
    }

    [Fact]
    public void Payload_media_read_from_config_keys()
    {
        var cfg = new Dictionary<string, string>
        {
            ["welcome_popup_media_type"] = "youtube",
            ["welcome_popup_youtube_url"] = "https://www.youtube.com/shorts/dQw4w9WgXcQ",
            ["welcome_popup_image_url"] = "",
        };
        var m = WelcomePopupEndpoints.ResolveMedia(cfg);
        Assert.Equal("youtube", m.MediaType);
        Assert.Equal("dQw4w9WgXcQ", m.YoutubeId);
        Assert.Equal("https://www.youtube.com/shorts/dQw4w9WgXcQ", m.YoutubeUrl);

        var legacy = WelcomePopupEndpoints.ResolveMedia(new Dictionary<string, string>
        {
            ["welcome_popup_image_url"] = "https://x/old.jpg",
        });
        Assert.Equal("image", legacy.MediaType);
        Assert.Equal("https://x/old.jpg", legacy.LegacyImageUrl);
    }

    [Theory]
    [InlineData("https://pezvo.in/offers", "https://pezvo.in/offers")]
    [InlineData("  https://www.youtube.com/watch?v=dQw4w9WgXcQ ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ")]
    [InlineData("/home/services/3f2b", "/home/services/3f2b")]
    [InlineData("/home/rewards", "/home/rewards")]
    [InlineData("http://pezvo.in", "")]
    [InlineData("javascript:alert(1)", "")]
    [InlineData("//evil.com/x", "")]
    [InlineData("pezvo.in/offers", "")]
    [InlineData("https://pezvo.in/a b", "")]
    [InlineData("", "")]
    [InlineData(null, "")]
    public void Media_link_must_be_https_or_app_path(string? input, string expected)
    {
        Assert.Equal(expected, WelcomePopupMedia.CleanLink(input));
    }

    [Fact]
    public void Media_link_label_and_problem()
    {
        Assert.Equal("", WelcomePopupMedia.CleanLinkLabel("See offer", ""));
        Assert.Equal("Learn more", WelcomePopupMedia.CleanLinkLabel("  ", "/home/rewards"));
        Assert.Equal("Watch on YouTube", WelcomePopupMedia.CleanLinkLabel(" Watch on YouTube ", "https://youtu.be/x"));
        Assert.Equal(40, WelcomePopupMedia.CleanLinkLabel(new string('a', 80), "/home").Length);

        Assert.Null(WelcomePopupMedia.LinkProblem(""));
        Assert.Null(WelcomePopupMedia.LinkProblem("/home/services"));
        Assert.NotNull(WelcomePopupMedia.LinkProblem("http://pezvo.in"));
    }
}
