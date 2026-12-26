// Helper.Ahead: thinking ahead. While a pause still has to show whether you have finished, your words are with Claude already. Guesses decides when, holds the gate and compares the words; this asks, and carries on.
// A guess leaves no trace here: no state, no sound, no bubble, nothing remembered, and your words allow nothing yet. All of that begins with the final words, in Run, as always. Only then, in Send, the answer to the guess may take the place of a new request.
// And when Claude takes unusually long, a second connection is asked the same. The first one that answers counts, see Race.
using System.Text.Json.Nodes;
namespace Blinkline;

public sealed partial class Helper {
    /// A request as it goes out. Fresh: the same for a connection that knows nothing of what came before. Frame: what stands around your words, and Looked: the reading of the screen that belongs to it. With another frame or another screen it would be another request.
    sealed record Letter(string Text, string Fresh, byte[]? Picture, string Frame, bool Blank, bool Same, DateTime Looked);
    /// One request on its way, on one connection or two. Turn: which of yours it belongs to. A guess belongs to none until its gate opens.
    sealed class Asked(Brain b, Letter l, Guess? g) {
        public Brain By => b; public Letter L => l; public Guess? Guess => g; public int Turn = -1; public readonly Race Race = new(); public Task<(string text, bool ok)> Answer = Task.FromResult(("", false)); readonly long sent = Environment.TickCount64; public double Age => (Environment.TickCount64 - sent) / 1000.0;
    }
    readonly Guesses guesses = new(); readonly Paces paces = new(); Asked? early, serving; Brain? second; string pondered = "", torn = ""; long fell; string fate = "none";
    /// Whatever comes back from Claude goes through here. What belongs to a guess waits behind its gate, and then it counts for the turn of the real request.
    void By(object? who, string kind, Action<int> go, Action? no = null, bool latest = false) {
        int at = turn; var q = who as Asked; bool waits = q?.Guess?.Waits == true; Kit.Ui(() => { void now() => go(waits ? q!.Turn : at); if (q?.Guess is { } g) g.Comes(kind, now, no ?? (() => { }), latest); else now(); });
    }
    Asked Asks(Brain b, Letter l, Guess? g = null) { var q = new Asked(b, l, g); torn = ""; q.Answer = b.Ask(l.Text, l.Picture, Model, q, () => q.Race.Signs(0)); return q; }

    // MARK: before the end

    /// Somebody speaks to Blinky, and nothing else is going on that the words could belong to.
    bool Idle => Ear.Ahead && Ready && !Busy && (talking || live) && answer == null && Dry == null && Goal == null && !numbered && !taking && !Dictates && flows.Now == null && !Risky && !(asked is { } a && Now - a < TimeSpan.FromSeconds(40));
    /// Is it done on this PC? What stands on the screen is looked at later, see Ponder.
    bool Local(string t) => Badges.Asks(t, numbered) != null || Phrases.Bye(t) || Phrases.Wants(t, Bubble.Shared.IsVisible) != null || Phrases.Halts(t) || Phrases.Nudge(t) || Back.Asks(t) != Back.Ask.No || Memory.Asks(t) || Goal.Word(t) != null || Leave.Only(t) || AgendaDesk.Shared.Knows(t) || dud.Length > 0 && dud == Phrases.Plain(t);
    /// A pause begins. The screen is read while the speech model reads the words.
    void Pauses() { if (early == null && Idle && DateTime.Now - peeked > TimeSpan.FromSeconds(1.2)) Peek(); }
    /// More has been read. rests: nothing was said since.
    void Reads(string said, bool rests) {
        if (!Ear.Ahead) return; var t = Learn.Right(said).Trim(); if (pondered.Length > 0 && !Guesses.Same(pondered, t)) pondered = ""; if (early != null && !guesses.Reads(t)) Forget();
        if (!rests || early != null || pondered.Length > 0 || !Idle) return; bool room = live && !talking && Filters;
        if (Guesses.Fits(t, new() { Free = true, Local = Local(t), Room = room, Meant = room && Meant.Surely(t, Air(false)), Made = guesses.Made })) _ = Ponder(t);
    }
    async Task Ponder(string t) {
        pondered = t; bool on() => pondered == t && early == null && Idle; if (peek == null || DateTime.Now - peeked > TimeSpan.FromSeconds(3) || peek.IsCompleted && !H.Same) Peek(); var see = await peek!; if (!on() || !H.Same || Shortcut(t, see) != null) return;
        if (brain == null || !brain.Running && !brain.Blank || brain.Tired) { NewBrain(); pondered = t; } var b = brain!; if (await Written(b, t, see, Mend(t).say, false, false, on) is not { } l || !on() || guesses.Begin(t) is not { } g) return;
        pondered = ""; Note("thinks ahead"); Drive.Told("(guess)", "", ""); var q = early = Asks(b, l, g); On.After(12, () => { if (early == q) Forget(); });          // nobody waits longer than that in the middle of a sentence
    }
    /// The guess is gone. Claude is told with the next request, so it doesn't take it for something that was done.
    void Forget() {
        pondered = ""; if (early is not { } q) { guesses.Drop(); return; } early = null; guesses.Drop(); Drive.Told("(guess dropped)", "", ""); q.By.Interrupt(); if (q.L.Blank) q.By.Blank = true; torn = "(This replaces my unfinished message. Nothing was done or shown for it.) ";
    }

    // MARK: the end

    /// The final words are here, and everything that is done without Claude has been ruled out. Is this what Claude is thinking about already? Then this is it, and otherwise it is forgotten.
    Asked? Taken(string text, string extra, bool same, bool sure) {
        fate = guesses.Made == 0 ? "none" : "wrong"; if (early is not { } q) { Forget(); return null; }
        bool fits = !same && q.By == brain && H.Same && H.LookedAt == q.L.Looked && Text.Clean(Native.Title(H.At.H)) == Text.Clean(H.At.Title) && !(q.Answer.IsCompleted && !q.Answer.Result.ok) && Framed(text, extra, same, sure, q.L.Blank) is var (a, z) && a + "\u0001" + z == q.L.Frame;
        if (guesses.Over(text, fits) == null) { Forget(); return null; } early = null; fate = "used"; return q;
    }
    /// The gate opens: what came before the end is done now.
    async Task Opens(Asked q, int mine) {
        q.Turn = mine; serving = q; aside = []; unsure = false; if (sought is { IsCompleted: false } s) await Task.WhenAny(s, Task.Delay(1500)); if (turn != mine) { q.Guess!.Refuse(); return; }          // which file you mean has to be known first, as always
        Drive.Told("(gate opens)", "", ""); var all = Answers(q, mine); q.Guess!.Run(); await all;
    }
    /// Stopped, or something new begins: nothing more of this one is done, whatever still arrives.
    void Ends() { serving?.Guess?.Refuse(); serving = null; second?.Close(); second = null; }
    async Task Answers(Asked q, int mine) {
        serving = q; On.After(Math.Max(.2, 8 - q.Age), () => { if (turn == mine && State == Stage.Thinking && Line == "Thinking" && serving == q && q.Race.Won < 0) { Line = "Claude takes longer than usual"; Set(Stage.Thinking); } });
        var (said, ok) = await Faster(q, mine); if (flow is { Whole: false } f && f.Turn == mine) f.Break("The plan broke off."); if (turn == mine) await End(said, ok, mine);
    }
    /// The answer, from the connection that is faster. The second one is only asked when the first gives no sign for unusually long, and never for something in the middle of a task, because it wouldn't know what that is about.
    async Task<(string text, bool ok)> Faster(Asked q, int mine) {
        var a = q.Answer; if (!Ear.Ahead || q.L.Same) return await a; bool open() => !a.IsCompleted && q.Race.Won < 0 && turn == mine; var most = paces.Long(q.L.Blank); while (open() && q.Age < most) await Task.WhenAny(a, Task.Delay(100)); if (!open() || !NightDesk.Online || !q.Race.Joins()) return await a;
        Note($"no sign after {q.Age:0.0} s, so a second connection is asked too"); var c = Another(); second = c; bool wins() { if (!q.Race.Signs(1)) return false; Kit.Ui(() => { if (second != c) return; second = null; Note($"the second connection was faster, after {q.Age:0.0} s"); var old = brain; brain = c; if (old != c) old?.Close(); }); return true; }
        void alone() { if (second == c) second = null; c.Close(); }
        var b = c.Ask(q.L.Fresh, q.L.Picture, Model, q, wins); Task<(string text, bool ok)>? x = a, y = b;
        while (true) {
            if (q.Race.Won == 0) { alone(); return await a; } if (q.Race.Won == 1) return await b;
            if (x is { IsCompleted: true }) { x = null; if (a.Result.ok && q.Race.Signs(0) || q.Race.Fails(0, BrainText.Plain(a.Result.text) is { Final: true })) { alone(); return a.Result; } }
            if (y is { IsCompleted: true }) { y = null; if (b.Result.ok && q.Race.Signs(1) || q.Race.Fails(1)) { alone(); return b.Result; } }
            await Task.WhenAny(new Task?[] { x, y, Task.Delay(50) }.OfType<Task>());
        }
    }
    /// For the log, once for every sentence, and only numbers: how long it took from your last sound to the first step, and what became of the guess.
    void First(string what = "first step") { if (fell == 0) return; var s = (Environment.TickCount64 - fell) / 1000.0; fell = 0; Note($"{what} {s:0.00} s after the last sound, guess {fate}, of all {guesses.Right} right and {guesses.Wrong} wrong"); fate = "none"; }
}
