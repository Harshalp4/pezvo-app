using Pezvo.API.Infrastructure.ExternalServices;

namespace Pezvo.API.Tests;

public class BlobNameTests
{
    [Theory]
    [InlineData("https://acct.blob.core.windows.net/pezvo/brand/abc_image.png", "brand/abc_image.png")]
    [InlineData("https://acct.blob.core.windows.net/pezvo/pickup-photos/9f3a/1/photo.jpg", "pickup-photos/9f3a/1/photo.jpg")]
    [InlineData("https://acct.blob.core.windows.net/pezvo/top.png", "top.png")]
    [InlineData("https://acct.blob.core.windows.net/pezvo/shoe-photos/a%20b/x.png", "shoe-photos/a b/x.png")]
    public void Blob_name_has_no_double_slashes(string url, string expected) =>
        Assert.Equal(expected, AzureBlobService.BlobNameFromUrl(new Uri(url)));
}
