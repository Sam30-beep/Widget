using System;
namespace Widget.Windows;
internal static class ReceiverIntegration {
    internal const string Downloads="https://github.com/Frank-Friemel/ShairportQt/releases";
    internal static bool IsAirPlay(string? source,string? marked) => !string.IsNullOrWhiteSpace(source) &&
        (source.Contains("ShairportQt",StringComparison.OrdinalIgnoreCase)||source.Contains("SonoraPlay",StringComparison.OrdinalIgnoreCase)||(!string.IsNullOrWhiteSpace(marked)&&string.Equals(source,marked,StringComparison.OrdinalIgnoreCase)));
}
