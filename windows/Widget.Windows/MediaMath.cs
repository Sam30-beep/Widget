using System;

namespace Widget.Windows;

// Keep arithmetic independent of WinRT so it can be tested without a media player.
internal static class MediaMath
{
    private const double MaxSeconds = 31_536_000; // guard against corrupt or overflowing timeline samples
    public static double SafeDuration(double value) => double.IsFinite(value) && value > 0 && value <= MaxSeconds ? value : 0;
    public static double SafeRate(double value) => double.IsFinite(value) && value >= 0 && value <= 16 ? value : 1;
    public static double Bound(double value, double duration)
    {
        double limit = SafeDuration(duration);
        return Math.Clamp(double.IsFinite(value) ? value : 0, 0, limit > 0 ? limit : MaxSeconds);
    }
    public static double Position(double start, double duration, bool playing, double rate, double age)
    {
        var elapsed = double.IsFinite(age) ? Math.Clamp(age, 0, MaxSeconds) : 0;
        return Bound(Bound(start, duration) + (playing ? elapsed * SafeRate(rate) : 0), duration);
    }
}
