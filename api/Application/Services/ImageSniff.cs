namespace Pezvo.API.Application.Services;

/// <summary>
/// Works out an uploaded image's real type from its first bytes. Phones don't
/// always label multipart parts (the customer app sent college IDs as
/// application/octet-stream), so the declared content type can't be trusted
/// either way.
/// </summary>
public static class ImageSniff
{
    public static string? Detect(ReadOnlySpan<byte> head)
    {
        if (head.Length >= 3 && head[0] == 0xFF && head[1] == 0xD8 && head[2] == 0xFF)
            return "image/jpeg";
        if (head.Length >= 8 && head[0] == 0x89 && head[1] == 0x50 && head[2] == 0x4E && head[3] == 0x47
            && head[4] == 0x0D && head[5] == 0x0A && head[6] == 0x1A && head[7] == 0x0A)
            return "image/png";
        if (head.Length >= 12 && head[0] == 'R' && head[1] == 'I' && head[2] == 'F' && head[3] == 'F'
            && head[8] == 'W' && head[9] == 'E' && head[10] == 'B' && head[11] == 'P')
            return "image/webp";
        return null;
    }

    /// <summary>Reads the first bytes of a seekable stream and rewinds it.</summary>
    public static async Task<string?> DetectAsync(Stream stream)
    {
        var buffer = new byte[12];
        var read = 0;
        while (read < buffer.Length)
        {
            var n = await stream.ReadAsync(buffer.AsMemory(read));
            if (n == 0) break;
            read += n;
        }
        if (stream.CanSeek) stream.Position = 0;
        return Detect(buffer.AsSpan(0, read));
    }
}
