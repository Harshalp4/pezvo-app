namespace Pezvo.API.Domain.Enums;

/// <summary>
/// Per-order alarm control for the ops app. Normal = the usual rules (test
/// orders follow the test_order_alarm_mode setting, quiet hours still apply);
/// Silent = alerts are shown but never ring; Off = no alarm push at all.
/// </summary>
public enum OrderAlarmMode
{
    Normal = 0,
    Silent = 1,
    Off = 2,
}
