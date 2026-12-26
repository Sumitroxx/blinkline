// Guesses: a request that leaves before the sentence is over. A pause has to last a while until it counts as the end, and Claude can think meanwhile. Until the end is certain, a gate holds back everything that comes of it.
//   idle      there is no guess
//   guessing  the words are with Claude, and nothing has come of it yet
//   gated     something came: steps, a call, words. It waits, and nobody sees or hears of it
//   open      the sentence ended with the same words: what waited is done now, in its order, and what still comes is done at once
//   gone      you went on speaking, called it off, or said something else in the end: what waited is refused, and so is all that still comes
// Out of guessing and gated there are only these two ways, and each is for good. Nothing but Over opens a gate, and only Over is given the words of the whole sentence.
// Race: when Claude takes unusually long, a second connection is asked the same, and here it is decided which of the two counts.
namespace Blinkline;

public sealed class Guess(string words) {
    public enum At { Guessing, Gated, Open, Gone }
    readonly Lock gate = new(); readonly List<(string Kind, Action Go, Action No)> waits = []; bool runs;
    /// What was sent. What you really said comes later, and only that allows anything.
    public string Words => words; public At State { get; private set; }
    public bool Waits { get { lock (gate) return State is At.Guessing or At.Gated; } }
    /// Something has come of it. go does it, and no says that it won't be done. Exactly one of the two is called, once. latest: it takes the place of the one before, as with a plan that grows.
    public void Comes(string kind, Action go, Action no, bool latest = false) {
        Action? then = null; lock (gate) {
            if (State == At.Gone) then = no; else if (State == At.Open && !runs) then = go;
            else { if (State == At.Guessing) State = At.Gated; int i = latest ? waits.FindIndex(w => w.Kind == kind) : -1; if (i < 0) waits.Add((kind, go, no)); else { then = waits[i].No; waits[i] = (kind, go, no); } }          // while what waited is being done, the new one stands behind it
        } then?.Invoke();
    }
    internal bool Opens() { lock (gate) { if (State is At.Open or At.Gone) return false; State = At.Open; runs = true; return true; } }
    /// Does what waited. Separate from the opening, because the app gets ready in between.
    public void Run() { Exception? bad = null; while (true) { Action go; lock (gate) { if (State != At.Open || waits.Count == 0) { runs = false; break; } go = waits[0].Go; waits.RemoveAt(0); } try { go(); } catch (Exception e) { bad ??= e; } } if (bad != null) throw bad; }
    /// Called off, before or after the opening: what still waits won't be done, and neither will anything that comes later.
    public void Refuse() { List<Action> l; lock (gate) { if (State == At.Gone) return; State = At.Gone; runs = false; l = [.. waits.Select(w => w.No)]; waits.Clear(); } foreach (var no in l) no(); }
}

public sealed class Guesses {
    /// So often in one sentence. Each one that was wrong cost Claude some work for nothing.
    public const int Most = 3;
    Guess? now; int made;
    /// The one that waits for the end of the sentence.
    public Guess? Now => now is { Waits: true } g ? g : null;
    /// How many this sentence had so far, and how many of all were right or wrong.
    public int Made => made; public int Right { get; private set; } public int Wrong { get; private set; }

    /// What is known at this moment.
    public sealed record Moment {
        /// Nothing is under way, no question is open, and somebody speaks to Blinky.
        public bool Free { get; init; }
        /// It is done on this PC, without Claude.
        public bool Local { get; init; }
        /// The microphone is open for everybody in the room, and these words are clearly for Blinky.
        public bool Room { get; init; } public bool Meant { get; init; }
        public int Made { get; init; }
    }
    /// Are these words worth a guess? They have to look like a whole request. One that ends in "and" or "to the" goes on for certain.
    public static bool Fits(string words, Moment m) => m.Free && !m.Local && (!m.Room || m.Meant) && m.Made < Most && Phrases.Plain(words).Parts().Length > 2 && !Phrases.Filler(words) && Phrases.Patience(words) < 2;

    static readonly HashSet<string> breaths = ["um", "umm", "uh", "uhh", "uhm", "er", "erm", "hm", "hmm", "mm", "mmm", "ah", "eh"];
    static string[] Bare(string t) => [.. t.ToLowerInvariant().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Select(w => w.Trim('.', ',', ';', '…').Replace('’', '\'')).Where(w => w.Length > 0 && !breaths.Contains(w))];
    /// The same request? Capitals, full stops, commas and an "um" may differ. Every other sign counts: "50" isn't "50%", and "delete it?" isn't "delete it".
    public static bool Same(string a, string b) => Bare(a) is { Length: > 0 } x && x.SequenceEqual(Bare(b));

    /// These words go to Claude now.
    public Guess? Begin(string words) { if (Now != null || made >= Most) return null; made++; return now = new(words); }
    /// More has been read. False: the words are others by now, and the guess is gone.
    public bool Reads(string words) { if (Now is not { } g || Same(g.Words, words)) return true; Drop(); return false; }
    /// The sentence is over, and these are its words. fits: what Claude was told besides is still so: the window, the screen, what you two just did. The guess to go on with, its gate open, or null, and then the request is sent anew.
    public Guess? Over(string words, bool fits = true) {
        made = 0; if (Now is not { } g) return null; if (!fits || !Same(g.Words, words) || !g.Opens()) { Drop(); return null; } Right++; now = null; return g;
    }
    /// Called off. True: there was one.
    public bool Drop() { if (Now is not { } g) return false; now = null; Wrong++; g.Refuse(); return true; }
    /// Another sentence begins.
    public void Anew() { Drop(); made = 0; }
}

/// Two connections were asked the same. The first one that answers counts, and from the other nothing is taken any more.
public sealed class Race {
    readonly Lock gate = new(); readonly bool[] failed = new bool[2]; bool two; int won = -1;
    /// 0 is the first connection, 1 the second, -1: nobody has answered yet.
    public int Won { get { lock (gate) return won; } }
    /// May the second one be asked? Not when somebody has answered, and only once.
    public bool Joins() { lock (gate) { if (two || won >= 0) return false; return two = true; } }
    /// An answer begins. False: it is too late, the other one counts.
    public bool Signs(int who) { lock (gate) { if (failed[who]) return false; if (won < 0) won = who; return won == who; } }
    /// It broke off. True: that was the last hope, or the one that counts, so this is the end. final: the other one would hear the same, such as that the limit is reached.
    public bool Fails(int who, bool final = false) { lock (gate) { failed[who] = true; if (won >= 0) return won == who; if (final || !two || failed[1 - who]) { won = who; return true; } return false; } }
}
/// How long Claude usually takes until its first sign, and what is unusually long.
public sealed class Paces {
    readonly Queue<double> last = new(); readonly Lock gate = new();
    public void Add(double s) { if (s <= 0) return; lock (gate) { last.Enqueue(s); if (last.Count > 9) last.Dequeue(); } }
    public double? Usual { get { lock (gate) { if (last.Count < 3) return null; var l = last.Order().ToArray(); return l[l.Length / 2]; } } }
    /// Three times the usual, but a second connection needs some seconds itself. first: the first request on a connection takes longer.
    public double Long(bool first) => Usual is { } u ? Math.Clamp(u * 3, 4, 9) + (first ? 1.5 : 0) : first ? 8 : 6;
}
