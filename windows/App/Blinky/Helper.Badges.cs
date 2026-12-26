// Numbers: everything in the front window that can be clicked gets a small number, and saying or typing that number clicks it. All of it happens on this PC, without Claude.
// The click is the same step that Claude would send, so Guard judges it like any other: deleting, sending and paying still wait for your yes.
using System.Text.Json.Nodes;
namespace Blinkline;

public sealed partial class Helper {
    /// On: the numbers come back after everything Blinky does, until you end them, use the window yourself, or leave them alone for a while.
    volatile bool numbered; const double NumbersIdle = 20; bool returning, followed; int pressing = -1, laying; List<Badges.Badge> badges = [], badgesWas = []; DateTimeOffset numbersAt, numbersUsed, numbersEnd; static readonly uint self = (uint)Environment.ProcessId;

    /// Sees every sentence first, whether it was said or typed. True: it was about the numbers, and nothing else has to be done with it.
    bool Numbers(string text, bool spoken) {
        if (Dry != null) return false; var ask = Badges.Asks(text, numbered);
        if (ask == Badges.Ask.Hide && (numbered || Now - numbersEnd < TimeSpan.FromMinutes(1))) { NoNumbers(); if (!Busy) Rested(); return true; }
        if (ask == Badges.Ask.Show) { if (pressing != turn) _ = ShowNumbers(text); return true; } if (!numbered) return false;
        if (Badges.Said(text) is not { } p) { if (spoken && Phrases.Bye(text)) NoNumbers(); return false; }
        void tell(string l, string f) { if (!Busy) Rested(); Bubble.Shared.Say(l, f); }
        if (!BadgeLayer.Shared.Up) { if (pressing != turn && !returning) return false; if (pressing != turn) tell("One moment", "The numbers are just coming"); return true; }          // it was read from numbers that are gone
        if (spoken && Risky && p.Bare) { tell($"Say “click {p.Number}”", "Something is playing sound, and a number alone could come from there"); return true; }
        numbersUsed = Now; if (badges.Find(x => x.Number == p.Number) is not { } b) { tell($"There is no {p.Number}", $"The numbers go up to {badges.Max(x => x.Number)}"); return true; }
        // Whoever has said it by now began before these numbers were there.
        if (spoken && Now - numbersAt < TimeSpan.FromSeconds(1.2) && !(badgesWas.Find(x => x.Number == p.Number) is { } w && Badges.Same(w.Item, b.Item))) { tell("The numbers just changed", "Please say it again"); return true; }
        _ = PressNumber(b, p, text); return true;
    }
    /// The same beginning as in Run. Above all, what your last request allowed is over: a number alone allows nothing, so Guard asks.
    int NewRequest(string text) {
        asked = null; mandates.Hear(text, null, false, !Risky, Goal != null); alone = away = false; if (Goal?.Phase == Goal.Step.Working) { Goal.Phase = Goal.Step.Held; CarryOn(Why.Aside); }
        back.Next(); if (Busy) Stop(true); int mine = ++turn; Heard = text; steps = idled = 0; softly = true; Bubble.Shared.Away(); Marks.Clear(); why = tip = lastTyped = dud = ""; hushed = declined = again = mending = tracing = false; okayed = null; last = null; tries.Clear(); trace.Clear(); did = []; clipAt = Native.GetClipboardSequenceNumber();
        if (Goal == null) { gave.Clear(); pasted = []; if (FileDesk.Given?.copy == 0) FileDesk.Given = null; } start = Venue; return mine;
    }
#if DEBUG
    /// What the numbers stand for, for a test: "3 Send, 4 Delete chat".
    internal string Numbered => (BadgeLayer.Shared.Up ? "" : "(not up) ") + string.Join(", ", badges.Select(b => $"{b.Number} {b.Item.Name.Pre(28)}")); internal int NumberOf(string name) => badges.Find(b => b.Item.Name.Contains(name, StringComparison.OrdinalIgnoreCase))?.Number ?? 0;
#endif
    void Rested() { Heard = ""; Set(live ? Stage.Listening : Stage.Off); }

    async Task ShowNumbers(string text) {
        int mine = NewRequest(text); pressing = mine; laying++; returning = false; numbered = true; numbersUsed = Now; BadgeLayer.Shared.Away(); if (!followed) { followed = true; Changed += () => Kit.Ui(FollowNumbers); Senses.Shared.Pointer += (x, y, down) => { if (down && numbered) Kit.Ui(() => { if ((BadgeLayer.Shared.Up || returning) && !Ours(x, y)) NoNumbers(); }); }; }
        // The screen was read while you were still speaking. That will do, unless you have touched something since.
        var old = DateTime.Now - peeked; var look = peek != null && old < TimeSpan.FromSeconds(4) && Environment.TickCount64 - Senses.Shared.UserAt > old.TotalMilliseconds && H.Same ? peek : On.Back(H.Look); peek = null; Line = "Looking"; Set(Stage.Thinking);
        await look; if (turn != mine) return; numbersUsed = Now; Bubble.Shared.Away(); Rested(); pressing = -1; if (numbered) await NumbersBack(true, 2);
    }
    async Task PressNumber(Badges.Badge b, Badges.Pick p, string text) {
        int mine = NewRequest(text); pressing = mine; laying++; returning = false; BadgeLayer.Shared.Away(); Note("a number"); var name = b.Item.Name; Line = name.Length > 0 ? name : $"Number {b.Number}"; Set(Stage.Acting); string r;
        try {
            var n = await On.Back(() => Beneath(b.Item)); if (turn != mine) return; var s = new JsonObject { ["do"] = "click", ["n"] = n }; if (p.Right) s["right"] = true; if (p.Twice) s["double"] = true;
            r = n == null ? "Something else is there now" : await Plan(new JsonObject { ["steps"] = new JsonArray(s) }, mine);
        } catch (Exception e) { Note("a number: " + e.GetType().Name); r = "It could not be clicked"; }
        if (turn != mine) return;          // you stopped it, or something else came in between
        bool ok = r.StartsWith("Done"); if (!away) numbersUsed = Now; if (ok) { aside.Add($"clicked “{Secret.Hide(name).Pre(80)}”"); Remember(name.Length > 0 ? name : "Done"); }
        Bubble.Shared.Away(); Rested(); pressing = -1;
        if (!ok && !declined) { var w = r.Replace("Stopped at step 1. ", ""); if (Rx.Hit("something else is there|has changed or is gone|nothing with that number|different window", w)) Bubble.Shared.Say("Something else is there now", "So nothing was clicked"); else Bubble.Shared.Say("That didn't work", w.Split('\n')[0].Split(". ")[0].Pre(140)); }
        if (numbered) await NumbersBack(ok);
    }
    /// Is a control with this name the one that Windows found under a point? The end of a name may change by itself, such as "2 min ago".
    static bool Fits(string name, string found) => name.Pre(24) == found.Pre(24) || name.StartsWith(found + " this whole window");
    static bool Alike(string a, string b) => a == b || a.StartsWith("text") && b.StartsWith("text");
    /// The number of what a click there would really hit, because that is what Guard has to judge. A row may have a button right in its middle, and a question of the page may lie over a link whose number is still to be seen.
    /// Null: something else covers it, so nothing is clicked.
    static int? Beneath(Aim.Item i) {
        if (H.Find(i.N, null, null) is not { Thing: not null } s) return i.N; var (x, y) = H.Center(s); var u = H.Under(x, y); if (u.role.Length == 0 || u.name.Length > 0 && Alike(i.Role, u.role) && Fits(i.Name, u.name)) return i.N;          // itself, or only words and pictures. What is gone, Step finds out
        var o = H.Items.Where(k => Alike(k.Role, u.role) && (u.name.Length == 0 || Fits(k.Name, u.name)) && x >= k.X && x < k.X + k.W && y >= k.Y && y < k.Y + k.H).MinBy(k => k.W * k.H); if (o?.N == i.N) return i.N;
        bool fine() => Guard.Click(u.name.Length > 0 ? u.name : o?.Name ?? "", u.role, u.secure, H.App, H.Bundle, H.Url, H.Near(x, y)) == Guard.Say.Fine;
        if (o == null) return fine() ? i.N : null; if (Badges.Inside(o, i) < .8) return null; return o.W * o.H <= i.W * i.H || !fine() ? o.N : i.N;          // it lies in the row, or the row around it takes the click
    }

    /// Is this point on something of Blinky's own? The numbers themselves don't count.
    static bool Ours(int x, int y) { var w = Native.GetAncestor(Native.WindowFromPoint(new() { X = x, Y = y }), 2); return w != 0 && w != BadgeLayer.Shared.Handle && Native.Pid(w) == self; }
    /// What can be clicked in this window and in the menus over it, and the part of the screen all of that takes. What lies under another window gets no number.
    static (List<Aim.Item>, Box) Within(Where at) {
        bool reaches(Aim.Item i) {
            int x = (int)(i.X + i.W / 2), y = (int)(i.Y + i.H / 2); var w = Native.GetAncestor(Native.WindowFromPoint(new() { X = x, Y = y }), 2); if (w == at.H) return true; if (w == 0) return false; var pid = Native.Pid(w); if (pid == self) return at.Window.Has(x, y); if (pid != at.Pid) return false;
            var u = H.Under(x, y); return u.name.Length > 0 ? Fits(i.Name, u.name) : Alike(i.Role, u.role);          // a menu of the same app lies there: only what is really in it counts, not what it covers
        }
        var l = H.Items.Where(reaches).ToList(); double a = at.Window.X, b = at.Window.Y, c = at.Window.Right, d = at.Window.Bottom; foreach (var i in l) if (!at.Window.Has(i.X + i.W / 2, i.Y + i.H / 2)) { a = Math.Min(a, i.X); b = Math.Min(b, i.Y); c = Math.Max(c, i.X + i.W); d = Math.Max(d, i.Y + i.H); }
        var s = Native.Desktop; a = Math.Max(a, s.X); b = Math.Max(b, s.Y); return (l, new(a, b, Math.Max(1, Math.Min(c, s.Right) - a), Math.Max(1, Math.Min(d, s.Bottom) - b)));
    }
    /// The numbers come over what is in front now. looked: it was read a moment ago.
    async Task NumbersBack(bool looked, int tries = 4) {
        int me = ++laying; returning = true; BadgeLayer.Shared.Away(); bool mine() => me == laying && numbered;
        for (int go = 0; go < tries; go++) {          // what was just opened may need a moment until there is something in it
            if (!looked) await On.Back(() => { Hands.Settle(.1 + .2 * go, 1.2); return H.Look(); }); looked = false; if (!mine()) return; if ((Now - numbersUsed).TotalSeconds > NumbersIdle) { NoNumbers(); return; } if (!H.Same) continue;
            var at = H.At; var (l, area) = await On.Back(() => Within(at)); if (!mine()) return; if (l.Count == 0) continue; returning = false; badgesWas = badges; badges = BadgeLayer.Shared.Put(l, area, null); numbersAt = Now; Note($"numbers: {badges.Count}"); _ = MindNumbers(me, at); return;
        }
        NoNumbers(); Bubble.Shared.Say("Nothing to number here", "The buttons of this window can’t be read");
    }
    /// While they are up: they go as soon as you use the window yourself, and come anew when another window opens or the content moves by itself.
    async Task MindNumbers(int me, Where at) {
        bool here() => me == laying && numbered && BadgeLayer.Shared.Up; List<Thing> some() { int k = Math.Max(1, badges.Count / 6); return [.. badges.Where((_, i) => i % k == 0).Select(b => H.Find(b.Item.N, null, null)?.Thing).OfType<Thing>()]; }
        static bool moved(Thing t) { var (x, y) = H.Center(new(t)); return Math.Abs(x - t.Frame.MidX) > 4 || Math.Abs(y - t.Frame.MidY) > 4 || !H.Still(t); } static bool rests(Native.POINT a, Native.POINT b) => Math.Abs(a.X - b.X) + Math.Abs(a.Y - b.Y) <= 2;
        var few = some(); var born = Now; int looks = 0; long user = Senses.Shared.UserAt; Native.GetCursorPos(out var was);
        for (int n = 1; ; n++) {
            await Task.Delay(50); if (!here()) return; if ((Now - numbersUsed).TotalSeconds > NumbersIdle) { NoNumbers(); return; }
            // You did something and the pointer didn't move: that was a key, the wheel or a button. Moving the pointer alone changes nothing. In Blinky's own panel you may type and click.
            long u = Senses.Shared.UserAt; Native.GetCursorPos(out var p); if (u != user) { user = u; if (rests(p, was)) { await Task.Delay(15); Native.GetCursorPos(out var q); if (!here()) return; if (rests(q, was) && !Ours(q.X, q.Y) && Native.Pid(Native.GetForegroundWindow()) != self) { NoNumbers(); return; } p = q; } } was = p;
            if (n % 3 != 0) continue; bool other = await On.Back(() => Hands.Front != at.H || Native.Frame(at.H) != at.Window || few.Count(moved) * 2 > few.Count); if (!here()) return; if (other) { _ = NumbersBack(false); return; }
            // A page often brings the rest of itself a little later. What is there already keeps its number.
            if (Busy || looks > 1 || (Now - born).TotalSeconds < (looks == 0 ? 1.2 : 3)) continue; looks++; await On.Back(H.Look); if (!here()) return; if (H.At.H != at.H) continue; var (l, area) = await On.Back(() => Within(at)); if (!here()) return; if (Busy) continue;
            if (l.Count > 0) { badgesWas = badges; badges = BadgeLayer.Shared.Put(l, area, badges); numbersAt = Now; few = some(); }
        }
    }
    /// Something else is being done meanwhile, such as "scroll down": they go for that long, and come back when it is over.
    void FollowNumbers() {
        if (!numbered || pressing == turn) return; if (State is Stage.Acting or Stage.Asking) { if (softly) numbersUsed = Now; laying++; returning = false; BadgeLayer.Shared.Away(); } else if (!Busy && !returning && !BadgeLayer.Shared.Up) _ = NumbersBack(false);
    }
    /// They go and don't come back. False: there were none.
    bool NoNumbers() { if (!numbered) return false; numbered = returning = false; laying++; numbersEnd = Now; badges = badgesWas = []; BadgeLayer.Shared.Away(); Senses.Shared.OwnEscape = Busy || live || talking; return true; }
}
