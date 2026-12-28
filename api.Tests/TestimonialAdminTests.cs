namespace Pezvo.API.Tests;

using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Pezvo.API.API.Endpoints;
using Pezvo.API.Application.Authorization;
using Pezvo.API.Application.DTOs.Common;
using Pezvo.API.Application.DTOs.Testimonial;
using Pezvo.API.Application.Services;
using Pezvo.API.Application.Validators;

/// <summary>Validation rules for a customer review: pure, no database.</summary>
public class TestimonialValidatorTests
{
    private static readonly UpsertTestimonialRequestValidator V = new();

    private static UpsertTestimonialRequest Req(
        string author = "Asha K.", string quote = "Shirts came back crisp.", int rating = 5,
        string? area = "Palava", string? service = "Wash + Iron", string? source = "Google",
        string? url = null, int sort = 0) =>
        new(author, area, service, quote, rating, source, url, false, sort);

    private static List<string> Errors(UpsertTestimonialRequest r) =>
        V.Validate(r).Errors.Select(e => e.ErrorMessage).ToList();

    [Fact]
    public void Valid_review_passes() => Assert.Empty(Errors(Req(url: "https://maps.app.goo.gl/abc")));

    [Fact]
    public void Optional_fields_may_be_empty() =>
        Assert.Empty(Errors(Req(area: null, service: "", source: " ", url: "")));

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Author_required(string author) => Assert.Contains("Author is required", Errors(Req(author: author)));

    [Fact]
    public void Author_max_80() =>
        Assert.NotEmpty(Errors(Req(author: new string('a', 81))));

    [Fact]
    public void Quote_required_and_max_600()
    {
        Assert.Contains("Quote is required", Errors(Req(quote: "")));
        Assert.Empty(Errors(Req(quote: new string('q', 600))));
        Assert.NotEmpty(Errors(Req(quote: new string('q', 601))));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(6)]
    [InlineData(-1)]
    public void Rating_outside_1_to_5_fails(int rating) =>
        Assert.Contains("Rating must be between 1 and 5", Errors(Req(rating: rating)));

    [Fact]
    public void Area_max_80() => Assert.NotEmpty(Errors(Req(area: new string('a', 81))));

    [Theory]
    [InlineData("Google")]
    [InlineData("whatsapp")]
    [InlineData("In person")]
    [InlineData("APP")]
    [InlineData("Other")]
    public void Known_sources_pass_in_any_case(string source) => Assert.Empty(Errors(Req(source: source)));

    [Fact]
    public void Unknown_source_fails() => Assert.NotEmpty(Errors(Req(source: "Instagram")));

    [Fact]
    public void Source_is_stored_in_canonical_spelling()
    {
        Assert.Equal("WhatsApp", UpsertTestimonialRequestValidator.CanonicalSource(" whatsapp "));
        Assert.Equal("In person", UpsertTestimonialRequestValidator.CanonicalSource("in person"));
        Assert.Null(UpsertTestimonialRequestValidator.CanonicalSource(""));
    }

    [Theory]
    [InlineData("http://g.co/review")]
    [InlineData("javascript:alert(1)")]
    [InlineData("not a link")]
    [InlineData("ftp://example.com/x")]
    public void Source_link_must_be_https(string url) =>
        Assert.Contains("Source link must start with https://", Errors(Req(url: url)));
}

/// <summary>Legacy invented testimonials config and permissions for the reviews admin.</summary>
public class TestimonialPolicyTests
{
    [Fact]
    public void Legacy_testimonials_config_is_not_public() =>
        Assert.DoesNotContain("testimonials", PublicConfigPolicy.Keys);

    [Theory]
    [InlineData("GET", "/api/admin/testimonials", "marketing.view")]
    [InlineData("POST", "/api/admin/testimonials", "marketing.manage")]
    [InlineData("PUT", "/api/admin/testimonials/0b9c", "marketing.manage")]
    [InlineData("PATCH", "/api/admin/testimonials/0b9c/published", "marketing.manage")]
    [InlineData("POST", "/api/admin/testimonials/0b9c/move", "marketing.manage")]
    [InlineData("DELETE", "/api/admin/testimonials/0b9c", "marketing.manage")]
    public void Reviews_admin_uses_marketing_permissions(string method, string path, string expected) =>
        Assert.Equal(expected, Permissions.RequiredFor(method, path));
}

/// <summary>Admin review endpoints against a real Postgres database.</summary>
[Collection("pg")]
public class TestimonialAdminEndpointTests
{
    private readonly PostgresFixture _pg;
    private static readonly UpsertTestimonialRequestValidator V = new();
    public TestimonialAdminEndpointTests(PostgresFixture pg) => _pg = pg;

    private static UpsertTestimonialRequest Req(string author = "Asha K.", bool published = false,
        string? source = "google", string? url = null, int rating = 5, int sort = 0) =>
        new(author, " Palava ", "Wash + Iron", " Shirts came back crisp. ", rating, source, url, published, sort);

    private async Task ClearAsync()
    {
        await using var db = _pg.NewContext();
        await db.Testimonials.ExecuteDeleteAsync();
    }

    private static int Status(IResult r) => ((IStatusCodeHttpResult)r).StatusCode ?? 200;

    private static T Data<T>(IResult r) => ((Ok<ApiResponse<T>>)r).Value!.Data!;

    private async Task<TestimonialDto> CreateAsync(UpsertTestimonialRequest req)
    {
        var r = await TestimonialEndpoints.CreateAsync(req, V, _pg.NewContext());
        Assert.Equal(200, Status(r));
        return Data<TestimonialDto>(r);
    }

    private async Task<List<TestimonialDto>> PublicAsync()
    {
        await using var db = _pg.NewContext();
        return await db.Testimonials.Where(t => t.IsPublished).OrderBy(t => t.SortOrder)
            .Select(t => new TestimonialDto(t.Id, t.Author, t.Area, t.Service, t.Quote, t.Rating,
                t.Source, t.SourceUrl, t.IsPublished, t.SortOrder, t.CreatedAt)).ToListAsync();
    }

    [Fact]
    public async Task Migrations_leave_legacy_testimonials_config_empty()
    {
        await using var db = _pg.NewContext();
        var row = await db.AppConfigs.SingleAsync(c => c.Key == "testimonials");
        Assert.Equal("[]", row.Value);
    }

    [Fact]
    public async Task No_reviews_are_seeded()
    {
        await using var db = _pg.NewContext();
        // Other tests in this class clear the table; a fresh migrate must start empty too.
        var seeded = await db.Testimonials.CountAsync(t => t.Author == "Sneha Patil" || t.Author == "Rahul Sharma" || t.Author == "Priya Desai");
        Assert.Equal(0, seeded);
    }

    [Fact]
    public async Task Create_trims_canonicalises_and_appends_at_end()
    {
        await ClearAsync();
        var a = await CreateAsync(Req("Asha K."));
        var b = await CreateAsync(Req("Ravi M.", source: "in person"));

        Assert.Equal("Palava", a.Area);
        Assert.Equal("Shirts came back crisp.", a.Quote);
        Assert.Equal("Google", a.Source);
        Assert.Equal("In person", b.Source);
        Assert.False(a.IsPublished);
        Assert.True(b.SortOrder > a.SortOrder);
    }

    [Fact]
    public async Task Create_rejects_invalid_review()
    {
        await ClearAsync();
        var r = await TestimonialEndpoints.CreateAsync(Req(url: "http://insecure.example"), V, _pg.NewContext());
        Assert.Equal(400, Status(r));
        r = await TestimonialEndpoints.CreateAsync(Req(rating: 9), V, _pg.NewContext());
        Assert.Equal(400, Status(r));
        await using var db = _pg.NewContext();
        Assert.Equal(0, await db.Testimonials.CountAsync());
    }

    [Fact]
    public async Task Update_changes_fields_and_404s_when_missing()
    {
        await ClearAsync();
        var a = await CreateAsync(Req());
        var upd = new UpsertTestimonialRequest("Asha K.", "Runwal Gardens", "Dry Clean", "Saree perfect.", 4,
            "WhatsApp", "https://wa.me/p/1", true, 0);

        var r = await TestimonialEndpoints.UpdateAsync(a.Id, upd, V, _pg.NewContext());
        Assert.Equal(200, Status(r));
        var d = Data<TestimonialDto>(r);
        Assert.Equal(("Runwal Gardens", "Dry Clean", "Saree perfect.", 4, "WhatsApp", true),
            (d.Area, d.Service, d.Quote, d.Rating, d.Source, d.IsPublished));
        Assert.Equal(a.SortOrder, d.SortOrder); // 0 keeps the current place

        Assert.Equal(404, Status(await TestimonialEndpoints.UpdateAsync(Guid.NewGuid(), upd, V, _pg.NewContext())));
        Assert.Equal(400, Status(await TestimonialEndpoints.UpdateAsync(a.Id, upd with { Author = "" }, V, _pg.NewContext())));
    }

    [Fact]
    public async Task Publish_and_unpublish_control_the_public_list()
    {
        await ClearAsync();
        var a = await CreateAsync(Req());
        Assert.Empty(await PublicAsync());

        var r = await TestimonialEndpoints.SetPublishedAsync(a.Id, new(true), _pg.NewContext());
        Assert.Equal(200, Status(r));
        Assert.Single(await PublicAsync());

        await TestimonialEndpoints.SetPublishedAsync(a.Id, new(false), _pg.NewContext());
        Assert.Empty(await PublicAsync());

        Assert.Equal(404, Status(await TestimonialEndpoints.SetPublishedAsync(Guid.NewGuid(), new(true), _pg.NewContext())));
    }

    [Fact]
    public async Task Move_swaps_neighbours_and_stops_at_the_ends()
    {
        await ClearAsync();
        var a = await CreateAsync(Req("A"));
        var b = await CreateAsync(Req("B"));
        var c = await CreateAsync(Req("C"));

        var r = await TestimonialEndpoints.MoveAsync(c.Id, new("up"), _pg.NewContext());
        Assert.Equal(new[] { "A", "C", "B" }, Data<List<TestimonialDto>>(r).Select(x => x.Author));

        r = await TestimonialEndpoints.MoveAsync(a.Id, new("up"), _pg.NewContext()); // already first
        Assert.Equal(new[] { "A", "C", "B" }, Data<List<TestimonialDto>>(r).Select(x => x.Author));

        r = await TestimonialEndpoints.MoveAsync(a.Id, new("down"), _pg.NewContext());
        var list = Data<List<TestimonialDto>>(r);
        Assert.Equal(new[] { "C", "A", "B" }, list.Select(x => x.Author));
        Assert.Equal(new[] { 1, 2, 3 }, list.Select(x => x.SortOrder));

        Assert.Equal(400, Status(await TestimonialEndpoints.MoveAsync(b.Id, new("sideways"), _pg.NewContext())));
        Assert.Equal(404, Status(await TestimonialEndpoints.MoveAsync(Guid.NewGuid(), new("up"), _pg.NewContext())));
    }

    [Fact]
    public async Task Delete_removes_and_404s_twice()
    {
        await ClearAsync();
        var a = await CreateAsync(Req());
        Assert.Equal(200, Status(await TestimonialEndpoints.DeleteAsync(a.Id, _pg.NewContext())));
        Assert.Equal(404, Status(await TestimonialEndpoints.DeleteAsync(a.Id, _pg.NewContext())));
    }

    [Fact]
    public async Task List_filters_by_published()
    {
        await ClearAsync();
        await CreateAsync(Req("Hidden"));
        await CreateAsync(Req("Shown", published: true));

        var all = Data<List<TestimonialDto>>(await TestimonialEndpoints.ListAsync(null, _pg.NewContext()));
        var pub = Data<List<TestimonialDto>>(await TestimonialEndpoints.ListAsync(true, _pg.NewContext()));
        Assert.Equal(2, all.Count);
        Assert.Equal(new[] { "Shown" }, pub.Select(x => x.Author));
    }
}
