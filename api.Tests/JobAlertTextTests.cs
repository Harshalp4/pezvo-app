using Pezvo.API.Application.Interfaces;
using Pezvo.API.Application.Services;

namespace Pezvo.API.Tests;

public class JobAlertTextTests
{
    private static readonly DateOnly Today = new(2026, 12, 20); // a Sunday

    [Theory]
    [InlineData(14, 0, 16, 0, "2–4 PM")]
    [InlineData(11, 0, 13, 0, "11 AM–1 PM")]
    [InlineData(8, 30, 10, 0, "8:30–10 AM")]
    [InlineData(0, 0, 2, 0, "12–2 AM")]
    public void Time_ranges_read_like_people_say_them(int sh, int sm, int eh, int em, string expected) =>
        Assert.Equal(expected, JobAlertText.TimeRange(new TimeOnly(sh, sm), new TimeOnly(eh, em)));

    [Fact]
    public void Slot_label_says_the_day()
    {
        var s = new TimeOnly(14, 0); var e = new TimeOnly(16, 0);
        Assert.Equal("Today 2–4 PM", JobAlertText.SlotLabel(Today, s, e, Today, false));
        Assert.Equal("Tomorrow 2–4 PM", JobAlertText.SlotLabel(Today.AddDays(1), s, e, Today, false));
        Assert.Equal("Tue 22 Dec 2–4 PM", JobAlertText.SlotLabel(Today.AddDays(2), s, e, Today, false));
        Assert.Equal("As soon as possible", JobAlertText.SlotLabel(Today, s, e, Today, true));
        Assert.Equal("Today", JobAlertText.SlotLabel(Today, null, null, Today, false));
        Assert.Equal("2–4 PM", JobAlertText.SlotLabel(null, s, e, Today, false));
        Assert.Null(JobAlertText.SlotLabel(null, null, null, Today, false));
    }

    [Fact]
    public void Names_services_and_amount()
    {
        Assert.Equal("Priya", JobAlertText.FirstName("  Priya Shah "));
        Assert.Null(JobAlertText.FirstName("  "));
        Assert.Equal("Dry clean, Ironing",
            JobAlertText.ServiceSummary(new (string?, int)[] { ("Ironing", 2), ("Dry clean", 3), ("ironing", 0) }));
        Assert.Equal("Wash, Iron +1 more",
            JobAlertText.ServiceSummary(new (string?, int)[] { ("Wash", 5), ("Iron", 3), ("Dry clean", 1) }));
        Assert.Null(JobAlertText.ServiceSummary(new (string?, int)[] { (null, 1), (" ", 2) }));
        Assert.Equal("₹1,250", JobAlertText.Rupees(1249.6m));
    }

    [Fact]
    public void New_job_body_has_who_when_what_where()
    {
        var body = JobAlertText.NewJobBody(false, "Thakurli", "B-402, Sai Krupa, Dombivli", 5,
            new JobAlertDetails("Priya Shah", "Today 2–4 PM", "Dry clean, Ironing", 1250m));
        Assert.Equal("Priya, Thakurli · Today 2–4 PM\n5 items · Dry clean, Ironing · ₹1,250\nB-402, Sai Krupa, Dombivli", body);
    }

    [Fact]
    public void New_job_body_copes_with_missing_facts()
    {
        Assert.Equal("New customer", JobAlertText.NewJobBody(false, null, null, 0, null));
        Assert.Equal("Thakurli · As soon as possible", JobAlertText.NewJobBody(true, "Thakurli", "Thakurli", 0, null));
        Assert.Equal("Asha · Tomorrow 8–10 AM\n1 item",
            JobAlertText.NewJobBody(false, " ", "", 1, new JobAlertDetails("Asha", "Tomorrow 8–10 AM")));
    }

    [Fact]
    public void Titles_name_the_kind_and_order()
    {
        Assert.Equal("★ PREMIUM pickup · PZV-20261220-0010", JobAlertText.NewJobTitle("PZV-20261220-0010", false, "premium"));
        Assert.Equal("⚡ EXPRESS pickup · URGENT · PZV-1", JobAlertText.NewJobTitle("PZV-1", true, "express"));
        Assert.Equal("New pickup · PZV-1", JobAlertText.NewJobTitle("PZV-1", false, "regular"));
    }

    [Fact]
    public void Push_payload_carries_new_keys_and_no_phone()
    {
        var p = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-9", false, "Thakurli", "B-402", 3, "premium",
            details: new JobAlertDetails("Priya Shah", "Today 2–4 PM", "Dry clean", 900m));
        Assert.Equal("Priya", p.Data["customerFirstName"]);
        Assert.Equal("Today 2–4 PM", p.Data["slotLabel"]);
        Assert.Equal("Dry clean", p.Data["serviceSummary"]);
        Assert.Equal("₹900", p.Data["amount"]);
        Assert.Equal("★ PREMIUM pickup · PZV-9", p.Data["title"]);
        Assert.StartsWith("Priya, Thakurli · Today 2–4 PM\n3 items", p.Data["body"]);
        Assert.DoesNotContain(p.Data.Keys, k => k.Contains("phone", StringComparison.OrdinalIgnoreCase));

        var bare = NotificationService.BuildNewJobPush(Guid.NewGuid(), "PZV-9", true, null, null, 0, "regular");
        Assert.Equal("", bare.Data["customerFirstName"]);
        Assert.Equal("As soon as possible", bare.Data["slotLabel"]);
        Assert.Equal("", bare.Data["amount"]);
    }

    [Fact]
    public void Missing_and_no_accept_alarms()
    {
        var (t, b) = JobAlertText.GarmentMissing("PZV-3", "Shirt", "Blue", "Can't find", "Not on the rail", "Ravi Kumar");
        Assert.Equal("Item missing · PZV-3", t);
        Assert.Equal("Shirt, Blue · Can't find\nNot on the rail\nReported by Ravi", b);
        Assert.Equal("Shirt · Damaged", JobAlertText.GarmentMissing("PZV-3", "Shirt", null, "Damaged", null, null).Body);

        var (t2, b2) = JobAlertText.NoRiderAccepted("PZV-4", 8, "Today 2–4 PM", "Thakurli", "Priya S");
        Assert.Equal("No rider accepted · PZV-4 (8 min)", t2);
        Assert.Equal("Waiting 8 min · Priya, Thakurli\nPickup: Today 2–4 PM\nAssign a rider now. The customer is waiting.", b2);
        Assert.StartsWith("Waiting 8 min\nAssign", JobAlertText.NoRiderAccepted("PZV-4", 8, null, null, null).Body);
    }
}
