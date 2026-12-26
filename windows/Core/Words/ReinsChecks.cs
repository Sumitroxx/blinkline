// The checks for Reins: Escape in the middle of a step.
namespace Blinkline;

public static class ReinsChecks {
    public static void Run(Action<string, bool> check) {
        bool go = true; int n = Reins.Held(() => go, () => { int i = 0; while (!Reins.Off) if (++i == 3) go = false; return i; }); check("reins: it ends in the middle", n == 3 && !Reins.Off);
        go = false; bool there = Reins.Held(() => go, () => Task.Factory.StartNew(() => Reins.Off, CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default).Result); check("reins: another thread goes on", !there);
        check("reins: one inside the other", Reins.Held(() => false, () => Reins.Held(() => true, () => Reins.Off)) && Reins.Held(() => true, () => Reins.Held(() => false, () => Reins.Off)) && Reins.Held(() => true, () => { Reins.Held(() => false, () => 0); return !Reins.Off; }));
        try { Reins.Held<int>(() => false, () => throw new InvalidOperationException()); } catch (InvalidOperationException) { } check("reins: gone after an error, and nothing holds without them", !Reins.Off);
    }
}
