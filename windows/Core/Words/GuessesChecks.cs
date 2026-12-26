// GuessesChecks: a guess never does anything before the sentence is over, and never anything that wasn't said. SelfTest finds it by its name.
// The second half plays random conversations against stand-ins, because the order in which words, pauses, answers and Escape come can't be foreseen.
namespace Blinkline;

public static class GuessesChecks {
    public static void Run(Action<string, bool> check) {
        void c(string n, bool ok) => check("thinking ahead: " + n, ok);
        {          // which words
            var m = new Guesses.Moment { Free = true }; bool fits(string t) => Guesses.Fits(t, m);
            c("a whole request", fits("open the settings and turn on night light") && fits("What does this page say?") && fits("write hello in the chat") && fits("search for cheap flights to Goa"));
            c("not half of one", !fits("open the settings and") && !fits("write a message to the") && !fits("search for,") && !fits("open") && !fits("open notepad") && !fits("") && !fits("um yeah okay so"));
            c("not when something else goes on, or it needs no Claude", !Guesses.Fits("what does this page say", m with { Free = false }) && !Guesses.Fits("what does this page say", m with { Local = true }));
            c("in the room only what is clearly meant", !Guesses.Fits("what does this page say", m with { Room = true }) && Guesses.Fits("what does this page say", m with { Room = true, Meant = true })); c("not again and again", Guesses.Fits("what does this page say", m with { Made = Guesses.Most - 1 }) && !Guesses.Fits("what does this page say", m with { Made = Guesses.Most }));
        }
        {          // the same request
            c("capitals, a full stop, a comma and an um", Guesses.Same("open the big folder", "Open the big folder.") && Guesses.Same("um, open the, uh, big folder", "Open the big folder") && Guesses.Same("write it’s late", "write it's late") && Guesses.Same("यह फ़ाइल खोलो", "यह फ़ाइल खोलो."));
            c("anything else is another one", !Guesses.Same("open the big folder", "open the big folder now") && !Guesses.Same("send it to Riya", "send it to Maya") && !Guesses.Same("make it 50", "make it 50%") && !Guesses.Same("delete it?", "delete it") && !Guesses.Same("don't send it", "do send it") && !Guesses.Same("go to -5", "go to 5") && !Guesses.Same("type 3.5", "type 35") && !Guesses.Same("", "") && !Guesses.Same("um", "uh") && !Guesses.Same("open it", "open it no"));
        }
        {          // the gate
            var l = new List<string>(); var k = new Guesses(); void comes(Guess g, string what, bool latest = false) => g.Comes(latest ? "plan" : "call", () => l.Add(what), () => l.Add("no " + what), latest);
            var a = k.Begin("open the big folder")!; c("it begins with nothing", a.State == Guess.At.Guessing && k.Now == a && k.Begin("another one here") == null); comes(a, "1", true); comes(a, "12", true); comes(a, "x"); c("what comes waits, and a plan that grew takes the place of the shorter one", a.State == Guess.At.Gated && l is ["no 1"]); l.Clear();
            c("more of the same words changes nothing", k.Reads("Open the big folder.") && l.Count == 0); var b = k.Over("Open the big folder."); c("the end opens it, but does nothing by itself", b == a && a.State == Guess.At.Open && l.Count == 0 && k.Now == null && k.Right == 1); comes(a, "y"); c("and what comes now stands behind what waited", l.Count == 0); a.Run(); c("then all of it is done, in its order", l is ["12", "x", "y"]); comes(a, "z"); c("and the rest at once", l is [.., "z"]); l.Clear(); a.Refuse(); comes(a, "w"); c("stopped later on: nothing more", l is ["no w"] && a.State == Guess.At.Gone);
        }
        {
            var l = new List<string>(); var k = new Guesses(); var a = k.Begin("open the big folder")!; a.Comes("call", () => l.Add("x"), () => l.Add("no x")); c("you go on: gone, and what waited is refused", !k.Reads("open the big folder on the left") && a.State == Guess.At.Gone && l is ["no x"] && k.Now == null && k.Wrong == 1); a.Comes("call", () => l.Add("y"), () => l.Add("no y")); a.Run(); c("what comes too late is refused as well", l is ["no x", "no y"]); c("the final words don't bring it back", k.Over("open the big folder") == null);
            k.Begin("open the big folder"); c("the wrong window", k.Over("open the big folder", false) == null && k.Now == null); for (int i = 0; i < Guesses.Most; i++) { k.Begin("one two three" + i); k.Reads("no"); } c("a few in one sentence", k.Begin("one two three") == null && k.Made == Guesses.Most); k.Anew(); c("and as many in the next", k.Begin("one two three") != null);
            var z = k.Now!; l.Clear(); z.Comes("call", () => l.Add("x"), () => l.Add("no x")); k.Over("one two three"); z.Refuse(); z.Run(); c("stopped between the opening and the first step", l is ["no x"]);
        }
        {          // two connections
            var r = new Race(); c("the first sign counts", r.Joins() && !r.Joins() && r.Signs(1) && !r.Signs(0) && r.Signs(1) && r.Won == 1); r = new(); c("nobody else is asked once there is an answer", r.Signs(0) && !r.Joins()); r = new(); r.Joins(); c("one breaks off, the other may still answer", !r.Fails(0) && r.Signs(1) && !r.Signs(0)); r = new(); r.Joins(); c("both break off", !r.Fails(1) && r.Fails(0)); r = new(); c("the only one breaks off", r.Fails(0) && !r.Joins()); r = new(); r.Joins(); c("the limit is reached for both", r.Fails(0, true) && !r.Signs(1)); r = new(); r.Joins(); r.Signs(0); c("the loser breaks off", !r.Fails(1) && r.Fails(0));
            var p = new Paces(); c("no idea yet", p.Usual == null && p.Long(false) == 6 && p.Long(true) == 8); foreach (var s in new[] { 1.2, 9, 1.4, 1.3, 1.5 }) p.Add(s); c("the middle of the last ones, not the average", p.Usual == 1.4 && Math.Abs(p.Long(false) - 4.2) < .001); for (int i = 0; i < 9; i++) p.Add(6); c("never forever", p.Long(false) == 9 && p.Long(true) == 10.5);
        }
        Talks(c); Races(c);
    }

    /// Random conversations. The stand-in for Claude knows nothing of the gate: it answers whatever it was asked, early or late, also after it was interrupted, as a real one may.
    static void Talks(Action<string, bool> c) {
        string[] words = ["open", "the", "big", "folder", "and", "write", "hello", "to", "Riya", "Maya", "now", "please", "Open", "um", "folder."]; bool early = false, foreign = false, twice = false, lost = false, order = false, many = false; int opened = 0, dropped = 0, real = 0, held = 0;
        for (int seed = 0; seed < 4000; seed++) {
            var r = new Random(seed); var k = new Guesses(); var asks = new List<(Guess? G, string Words, int No)>(); var fate = new Dictionary<int, string>(); var done = new List<(int Id, int No)>(); int things = 0, guesses = 0; var said = new List<string>(); int allowed = -1; bool window = true;          // allowed: the request whose steps may happen now
            void comes(int no) {
                var (g, _, _) = asks[no]; int id = things++; fate[id] = "waits"; void go() { if (fate[id] != "waits") twice = true; fate[id] = "done"; if (allowed != no) early = true; if (done.Any(d => d.No == no && d.Id > id)) order = true; done.Add((id, no)); } void refuse() { if (fate[id] != "waits") twice = true; fate[id] = "refused"; }
                if (g != null) { g.Comes("call", go, refuse); if (fate[id] == "waits") held++; } else if (allowed == no) go(); else refuse();
            }
            void stop() { if (allowed >= 0) asks[allowed].G?.Refuse(); allowed = -1; }          // whatever was being done ends, because you said or did something else
            for (int step = 0; step < 60; step++) switch (r.Next(12)) {
                case 0 or 1 or 2: said.Add(words[r.Next(words.Length)]); break;          // you speak on. It is only noticed with the next reading
                case 3 or 4: k.Reads(string.Join(' ', said)); break;
                case 5 or 6: {          // a pause
                    var t = string.Join(' ', said); if (!k.Reads(t)) dropped++; if (said.Count == 0 || k.Begin(t) is not { } g) break; asks.Add((g, t, asks.Count)); if (++guesses > Guesses.Most) many = true; break; }
                case 7 or 8: if (asks.Count > 0) comes(r.Next(3) == 0 ? r.Next(asks.Count) : asks.Count - 1); break;
                case 9: {          // the end of the sentence, now and then with other words than at the pause
                    if (said.Count == 0) break; if (r.Next(6) == 0) said[^1] = words[r.Next(words.Length)]; var t = string.Join(' ', said); var was = k.Now; stop(); int before = done.Count; var g = k.Over(t, window); if (done.Count != before) early = true; guesses = 0; said.Clear();
                    if (g != null) { opened++; int no = asks.FindIndex(a => a.G == g); if (g != was || !window || !Guesses.Same(asks[no].Words, t)) foreign = true; if (r.Next(8) == 0) { g.Refuse(); g.Run(); if (done.Count != before) early = true; break; } allowed = no; g.Run(); }
                    else { if (was is { State: not Guess.At.Gone }) lost = true; real++; asks.Add((null, t, asks.Count)); allowed = asks.Count - 1; } window = true; break; }
                case 10: k.Drop(); stop(); if (r.Next(2) == 0) { k.Anew(); said.Clear(); guesses = 0; } break;          // Escape, or another request by hand. The app counts up its turn, so nothing of the request before is done any more
                default: window = r.Next(3) > 0; break;
            }
            k.Anew(); if (asks.Any(a => a.G is { Waits: true })) lost = true; foreach (var (id, f) in fate) if (f == "waits") lost = true;
        }
        c("random: nothing happens before the sentence is over", !early); c("random: only what was really said is done", !foreign); c("random: never twice, and never both done and refused", !twice); c("random: nothing waits forever", !lost); c("random: in its order", !order); c("random: a few guesses in one sentence", !many); c($"random: all of it was really tried ({opened} opened, {dropped} gone, {real} without a guess, {held} waited)", opened > 1000 && dropped > 1000 && real > 1000 && held > 1000);
    }
    static void Races(Action<string, bool> c) {
        bool two = false, none = false, late = false; for (int seed = 0; seed < 4000; seed++) {
            var r = new Random(seed); var x = new Race(); bool joined = false; var alive = new[] { true, false }; int doing = -1; bool over = false; var signs = new bool[2];
            for (int i = 0; i < 14 && !over; i++) { int who = r.Next(2); switch (r.Next(4)) {
                case 0: if (!joined && x.Joins()) { joined = alive[1] = true; if (doing >= 0) late = true; } break;
                case 1 or 2: if (!alive[who]) break; signs[who] = true; if (x.Signs(who)) { if (doing >= 0 && doing != who) two = true; doing = who; } else alive[who] = false; break;
                default: if (!alive[who]) break; alive[who] = false; over = x.Fails(who); if (!over && doing == who) none = true; if (over && doing < 0 && alive[1 - who]) none = true; break; } }
            if (!over && doing < 0 && !alive[0] && !alive[1]) none = true;          // nobody is left, and nobody was told
        }
        c("random: only one of two connections is ever carried on with", !two && !late); c("random: somebody always answers, or the failure is told", !none);
    }
}
