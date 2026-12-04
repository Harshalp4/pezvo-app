namespace Pezvo.API.Application.DTOs.Analytics;

using System.Text.Json;

/// Body of POST /api/events: { "events": [ ... ] } (max 100).
public record AnalyticsEventBatch(List<AnalyticsEventItem>? Events);

/// One event. occurredAt is an ISO-8601 string (kept as a string so one bad
/// timestamp can't fail the whole batch at model binding).
public record AnalyticsEventItem(
    string? Name,
    string? AnonymousId,
    string? SessionId,
    string? Platform,
    string? AppVersion,
    string? Screen,
    JsonElement? Properties,
    string? OccurredAt);

public record AnalyticsEventsAcceptedDto(int Accepted);

public record AnalyticsFunnelStepDto(string Step, int Users);
public record AnalyticsEventCountDto(string Name, int Count);
public record AnalyticsSearchTermDto(string Term, int Count);

/// GET /api/admin/analytics/summary?days=7
public record AnalyticsSummaryDto(
    List<AnalyticsFunnelStepDto> Funnel,
    List<AnalyticsEventCountDto> TopEvents,
    List<AnalyticsSearchTermDto> SearchesWithoutResults);
