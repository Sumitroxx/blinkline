// Slips: an error that is caught, so that everything around it goes on. That is right, but it can also mean that a whole part never works, as when no file at all was found.
// So the log hears of it: what kind of error it was and where, never what it said, because that may hold a path, a name or what was on the screen.
using System.Runtime.CompilerServices;
namespace Blinkline;

public static class Slips {
    static readonly Dictionary<string, int> seen = []; static readonly Lock gate = new();
    public static Action<string>? Say;
    /// The first time it is said, and then the tenth, the hundredth and so on. So one that happens all the time is told from one that happened once, and doesn't fill the log.
    public static void Note(Exception e, [CallerMemberName] string at = "", [CallerFilePath] string file = "") {
        var x = e; while (x is AggregateException or TypeInitializationException or System.Reflection.TargetInvocationException && x.InnerException is { } i) x = i; var k = $"{x.GetType().Name} {(x is System.ComponentModel.Win32Exception w ? w.NativeErrorCode : x.HResult):X8} in {file.Split('/', '\\')[^1].Split(".cs")[0]}.{at}"; int n;
        lock (gate) n = seen[k] = seen.GetValueOrDefault(k) + 1; if (Counts(n)) Say?.Invoke("slipped: " + k + (n > 1 ? $", {n} times" : ""));
    }
    static bool Counts(int n) { while (n % 10 == 0) n /= 10; return n == 1; }
}
