using Widget.Windows;

int checks = 0;
void Check(string name, double actual, double expected)
{
    if (!double.IsFinite(actual) || Math.Abs(actual - expected) > 0.00001)
        throw new Exception($"{name}: expected {expected}, got {actual}");
    Console.WriteLine($"PASS: {name}");
    checks++;
}
Check("playing", MediaMath.Position(12, 180, true, 1, 3), 15);
Check("paused", MediaMath.Position(12, 180, false, 1, 3), 12);
Check("double speed", MediaMath.Position(12, 180, true, 2, 3), 18);
Check("clamp end", MediaMath.Position(179, 180, true, 1, 3), 180);
Check("negative seek", MediaMath.Bound(-1, 180), 0);
Check("unknown duration", MediaMath.Position(12, 0, true, 1, 3), 15);
Check("future timestamp", MediaMath.Position(12, 180, true, 1, -3), 12);
Check("invalid duration", MediaMath.SafeDuration(double.NaN), 0);
Check("invalid position", MediaMath.Bound(double.PositiveInfinity, 180), 0);
Check("invalid rate", MediaMath.Position(12, 180, true, double.NaN, 3), 15);
Check("zero rate", MediaMath.Position(12, 180, true, 0, 3), 12);
Console.WriteLine($"{checks} timeline tests passed.");
