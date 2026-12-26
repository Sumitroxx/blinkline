// Helper.Back: "take it back". Every step that worked is noted here together with what it was like before, and turned round when you say so. Back decides, this looks and acts.
// Taking back is safe by itself. The only keys it presses are ctrl+shift+t, ctrl+z and ctrl+y, on the way that Guard sees. For the rest it puts back values, windows, files and times.
using System.IO; using System.Text.Json.Nodes;
namespace Blinkline;

public sealed partial class Helper {
    readonly Back back = new(); readonly Lock pace = new(); bool taking; volatile bool sweeps;
    /// For the page: is there something to take back, what is it, and do it.
    public bool CanTakeBack => !taking && back.Can(Now); public string LastDone => back.Last(Now); public string LastAsked => taking ? "" : back.Asked(Now).Pre(300); public void TakeBack() => Taking("Take it back");

    // MARK: noting what was done

    void Put(string asked, Back.Step? s) {
        if (s == null) return; back.Add(asked, s, Now); if (sweeps) return; sweeps = true; On.After(Back.Keeps.TotalSeconds + 2, Sweep);
    }
    /// Forgets what is too old, also when nobody asks for it.
    void Sweep() { if (back.Tidy(Now)) On.After(60, Sweep); else sweeps = false; Changed?.Invoke(); }
    sealed record Filed(string From, string To, string Job); sealed record Alarm(bool Before, int Dial, DateTime? Ends);
    /// What there is just before a step: where it happens, and what stands in the field.
    sealed record Eve(string Asked, string Name, string What, string Role, Guard.Kind? Yes, bool Sends, Where At, Hands.Stand Stood, (string Id, string? Text) Field, bool Strip, bool Fresh, int N, string File);
    /// In the background, right before the step. It never stops one: when it can't look, nothing is noted.
    Eve? Before(string name, JsonObject a, string what, Guard.Say say, Where at) {
        try {
            if (name is not ("click" or "menu" or "key" or "type" or "drag" or "open" or "file")) return null; bool key = name == "key", type = name == "type"; var t = name == "click" ? At(a)?.Thing : null; int n = (int)(Num(a, "f") ?? 0); double k = at.H == 0 ? 1 : Native.GetDpiForWindow(at.H) / 96.0;
            return new(Heard, name, key ? Str(a, "keys") : type ? Str(a, "text") : name == "file" ? Str(a, "action") : name == "open" && Str(a, "what").Contains("://") ? "://" : what, t?.Role ?? (key ? H.Focused.role : ""), (say as Guard.Say.Ask)?.K, Answered.Sends(name, what) && Goal.Assistant(at.App, at.Url), at, Back.Browser(at.Bundle) && (key ? Rx.Hit("(w|f4)$", what) : name is "click" or "menu" && Rx.Hit("^close", what)) ? H.Stands(true) : default,
                type || key && back.Typing(Heard, at.H) != null ? H.Held : default, t != null && t.Frame.MidY < at.Window.Y + 46 * k, Flag(a, "replace"), n, name == "file" ? FileDesk.At(n) ?? "" : "");
        } catch (Exception e) { Note("before a step: " + e.GetType().Name); return null; }
    }
    /// In the background, once the step has worked and the screen is calm.
    int After(Eve? e) { try { if (e != null) lock (pace) Leaves(e); } catch (Exception x) { Note("after a step: " + x.GetType().Name); } return 0; }
    void Leaves(Eve e) {
        var at = e.At; void put(Back.Step? s) => Put(e.Asked, s == null ? null : s with { Window = at.H, Pid = at.Pid }); bool sent = e.Yes == Guard.Kind.Send || e.Sends;
        if (e.Name == "file") {
            var n = Path.GetFileName(e.File); switch (e.What) {
                case "move" or "rename": put(FileDesk.Last is { } l && l.From == e.File ? new(Back.Kind.File, n) { Did = $"{(e.What == "move" ? "moved" : "renamed")} “{n.Upto(40)}”", Was = new Filed(l.From, l.To, l.Job) } : new(Back.Kind.Stays, $"“{n.Upto(40)}” stays where it is now")); break; case "trash": put(new(Back.Kind.File, n) { Did = $"put “{n.Upto(40)}” in the Recycle Bin", Was = new Filed(e.File, "", "") }); break;
                case "folder": if (FileDesk.Made is { } d) put(new(Back.Kind.File, Path.GetFileName(d)) { Did = $"made the folder “{Path.GetFileName(d).Upto(40)}”", Was = new Filed("", d, "") }); break; case "undo": back.Drop(s => s.Was is Filed { To.Length: > 0 } m && !Exists(m.To)); break; case "open": put(new(Back.Kind.Stays, $"“{n.Upto(40)}” stays open") { Quiet = true }); break; } return;
        }
        if (e.Name == "type") {          // in a terminal ctrl+z ends a program, and in File Explorer it takes back the last file
            var (id, now) = H.Held; bool can = e.Yes == null && !Guard.Shell(at.Bundle, H.Focused.name) && at.Bundle != "explorer" && id.Length > 0 && id == e.Field.Id && e.Field.Text != null && now != null && Back.Has(now, e.What) && Back.Flat(now) != Back.Flat(e.Field.Text);
            put(can ? new(Back.Kind.Text, at.App) { Was = new Back.Typed(id, Back.Flat(e.Field.Text!), Back.Flat(now!), e.What, e.Fresh) } : Back.Left("type", e.What, "", at.App, at.Bundle, e.Yes)); return;
        }
        var s = Back.Left(e.Name, e.What, e.Role, at.App, at.Bundle, e.Yes, e.Sends, Secret.Closed(e.Stood.Title ?? ""), Back.Blank(e.Stood.Url ?? ""), e.Strip);
        if (s?.Kind == Back.Kind.Tabs && Native.IsWindow(at.H) && Native.IsWindowVisible(at.H) && Native.GetForegroundWindow() is var f && f != at.H && Native.Pid(f) == at.Pid) return;          // the page asks something first, such as whether to leave it, so the tab is still there
        if (e.Name == "key" && back.Typing(e.Asked, at.H) is { } t && !sent) {
            var (id, now) = H.Held; bool enter = Combo.Of(e.What) is { Key: "return" }, here = id == t.Field && now != null; var n = Back.Flat(now ?? ""); if (here && enter && n == t.After && now != e.Field.Text) return;          // only a new line. If nothing changed at all, Return did something else, such as a search
            if (here && n != t.After && (!enter || Back.Has(n, t.Text))) { back.Grows(e.Asked, at.H, n); return; } if (enter) back.Gone(e.Asked, at.H);
        }
        if (sent) back.Gone(e.Asked, at.H); put(s);
    }
    static bool Exists(string p) => p.Length > 0 && (File.Exists(p) || Directory.Exists(p));
    /// Carries out what needs no thinking, see Pc_, and notes what it was like before. In the background.
    (bool ok, string say) Doing(Move m) {
        if (m.Kind == "window") return Doing(m.Arg, m.Target, null);
        lock (pace) {
            var asked = Heard; bool on = m.Arg == "on"; Func<Back.Step?> note = () => Back.Left(m);
            if (m.Kind == "layout") { var (did, say, was) = Desk.Lay(m.Arg, m.Target); if (did && was.Count == 0) Put(asked, Back.Value(Back.Kind.Place, true, true, "")); foreach (var p in was) Put(asked, Its(p, "changed the window of " + p.App)); return (did, say); }
            try { switch (m.Kind) {
                case "volume": { double? v = Pc.Volume; var q = Pc.Muted; note = () => Back.Value(Back.Kind.Volume, v is { } x ? (x, q == true) : null, Math.Abs((Pc.Volume ?? -1) - (v ?? 0)) < .005 && Pc.Muted == q, "changed the volume"); break; }
                case "mute": { var q = Pc.Muted; note = () => Back.Value(Back.Kind.Mute, q, q == on, ""); break; } case "brightness": { var v = Pc.Brightness; note = () => Back.Value(Back.Kind.Brightness, v, false, ""); break; }
                case "dark": { var (d, b) = (Pc.DarkMode, Pc.DarkBar); note = () => Back.Value(Back.Kind.Dark, d == null ? null : (d == true, (b ?? d) == true), d == on && b == on, on ? "turned dark mode on" : "turned dark mode off"); break; }
                case "awake": { var (w, u) = (Pc.KeepAwake, Pc.AwakeUntil); note = () => Back.Value(Back.Kind.Awake, (w, u), w == on && u == null, on ? "kept the PC awake" : "let the PC sleep"); break; }
                case "timer" or "break": { var (a, d) = (FocusTimer.Active, FocusTimer.Minutes); bool rest = m.Kind == "break"; note = () => new(Back.Kind.Timer, rest ? "Break" : "Timer") { Did = (rest ? "started a break of " : "set a timer for ") + $"{m.N} minute{(m.N == 1 ? "" : "s")}", Was = new Alarm(a, d, FocusTimer.EndsAt) }; break; }
                case "key" or "type": { var e = Before(m.Kind, new() { [m.Kind == "key" ? "keys" : "text"] = m.Arg }, m.Arg, Guard.Say.Fine, H.At); note = () => { if (e != null) { if (e.Name == "key") Thread.Sleep(90); Leaves(e); } return null; }; break; }
            } } catch (Exception e) { Note("before a command: " + e.GetType().Name); }
            var r = Pc_.Do(m); if (r.ok) try { Put(asked, note()); } catch (Exception e) { Note("after a command: " + e.GetType().Name); } return r;
        }
    }
    static Back.Step Its(Desk.Place p, string did) => new(Back.Kind.Place, p.App) { Window = p.H, Pid = p.Pid, Was = p, Did = did };
    /// One thing with one window. The one that is meant is found first, so what is noted and what is moved is the same.
    (bool ok, string say) Doing(string how, string app, int? n) {
        lock (pace) {
            how = how.ToLowerInvariant(); var asked = Heard; var w = n == null && app.Length > 0 ? Desk.Named(app) ?? Desk.Find(null, app) : Desk.Find(n, app); var was = w == null ? null : Desk.PlaceOf(w.H); var r = Desk.Act(how, w == null ? app : "", w?.N ?? n); if (!r.ok || w == null) return r;
            if (how == "close") { Put(asked, Back.Shut(w.App, w.Program)); return r; } if (was == null || how == "show" && !was.Small) return r;
            var did = how switch { "minimize" => "minimized ", "maximize" => "maximized ", "show" or "restore" => "brought back ", _ => $"put on the {how.Replace(" half", "")}: " } + w.App; Put(asked, Desk.PlaceOf(w.H) is { } now && now.Same(was) ? Back.Value(Back.Kind.Place, was, true, "") : Its(was, did)); return r;
        }
    }
    /// A reminder or a job that was just put on the list can be cancelled again. act: what else was done there.
    void Promised(int last, string act = "") {
        var l = AgendaDesk.Shared.Agenda.Open.Where(e => e.N > last).ToList(); foreach (var e in l) Put(Heard, new(Back.Kind.Reminder, e.Job ? "Job" : "Reminder") { Did = (e.Job ? "planned a job: " : "set a reminder: ") + e.What.Upto(50), Was = e.N });
        if (l.Count == 0 && act is "change" or "cancel" or "done" or "later") Put(Heard, new(Back.Kind.Stays, "What I changed on your list stays"));
    }
    (string line, string facts)? Promise(string text) { int n = AgendaDesk.Shared.Agenda.Last; var r = AgendaDesk.Shared.Hears(text); if (r != null) Promised(n); return r; }

    // MARK: taking it back

    /// Is this "take it back"? Then it is under way. Something else may be playing in the room, or you taught it another meaning: then it isn't.
    bool Backs(string t) {
        if (taking || Dry != null || Risky || !Ready || Back.Asks(t) is var k && k == Back.Ask.No || Learn.Taught(t) is { } l && Learn.Plainly(l.Said).SequenceEqual(Learn.Plainly(t))) return false;
        if (flowed.t is { Length: > 0 } && DateTime.Now - flowed.at < TimeSpan.FromMinutes(3) && !Busy && !(trail.LastOrDefault()?.At > flowed.at)) { _ = FlowTypes("scratch that"); Rested(); return true; }          // dictated words were the last thing that happened
        if (k == Back.Ask.Plain && !back.Can(Now)) { if (Busy || Phrases.Plain(Reflex.Tidy(t)) == "undo") return false; _ = Run("undo"); return true; }          // nothing of its own: the app in front takes back its last change, as before
        Taking(t); return true;
    }
    async void Taking(string said) {
        if (taking) return; taking = true; int mine = turn; try {
            bool busy = Busy, held = Goal?.Phase == Goal.Step.Working; if (held) { coming++; Goal!.Phase = Goal.Step.Held; waits = false; NightDesk.Shared.Asks(Goal.Id, "You took something back"); Goal.Tell("The user took back what was done last. Don't do that again unless they say so"); Keep(); }          // or the task would do it once more
            if (busy) Stop(true); mine = ++turn; Heard = said; steps = 0; did = []; alone = hushed = false; asked = null; okayed = null; last = null; peek = null; wrote = ("", ""); lastTyped = cut = why = tip = ""; softly = true; Bubble.Shared.Away(); Marks.Clear(); Line = "Taking it back"; Set(Stage.Acting); Note("takes back");
            if (Native.Pid(Native.GetForegroundWindow()) == (uint)Environment.ProcessId) { PanelHost.Close?.Invoke(); await Task.Delay(250); }          // the button was in the panel
            Back.Request? r = null; List<Back.Result> l = []; bool none; await lane.WaitAsync(); try {          // a step that is still under way ends first, and is noted
                await On.Back(() => { lock (pace) return 0; }); if (turn != mine) return; none = busy && !back.Began; if (!none) r = back.Take(Now); Learn.Went("", start, []);          // and it is no habit to keep
                var todo = r == null ? [] : r.Order.ToList(); for (int i = 0; i < todo.Count; i++) { var s = todo[i]; Watch.Shared.Mine(); l.Add(s.Turns ? await While(mine, () => Turned(s, () => turn == mine)) : new(s)); if (turn != mine) { back.Return(r!, Enumerable.Reverse(todo.Skip(i + 1)), Now); return; } } Watch.Shared.Mine();
            } finally { lane.Release(); }
            // It was still at work and hadn't done anything. What an earlier request did is not what you mean.
            var (line, facts) = none ? ("Stopped", "Nothing was done yet") : Back.Say(l); if (held) facts += (facts.Length > 0 ? "\n" : "") + "The task waits. Say “go on” when it should"; aside.Add(said);
            var good = l.Where(x => x.S.Turns && x.Bad == null).Select(x => x.S).Reverse().ToList(); did = good.Count > 0 ? ["took back: " + Back.Words(new(said, Now) { Steps = good })] : []; Remember(Secret.Hide(facts.Length > 0 ? line + ". " + facts.Replace("\n", ". ") : line)); Quickly(line, facts, 3);
        } catch (Exception e) { Note("take back: " + e.GetType().Name); if (turn == mine) Fail("I couldn't take it back", false); } finally { taking = false; Changed?.Invoke(); }
    }
    /// One step turned round, in the background. go: nobody has stopped it.
    Back.Result Turned(Back.Step s, Func<bool> go) {
        try { switch (s.Kind) {
            case Back.Kind.Tabs: return Tabs(s, go); case Back.Kind.Text: return Untype(s, go); case Back.Kind.Place: return new(s, Desk.PutBack((Desk.Place)s.Was!)); case Back.Kind.File: return Unfile(s, (Filed)s.Was!);
            case Back.Kind.Volume: { var (v, q) = ((double, bool))s.Was!; return new(s, Pc.SetVolume(v) && (!q || Pc.SetMuted(true)) ? null : "The volume didn't change"); } case Back.Kind.Mute: return new(s, Pc.SetMuted((bool)s.Was!) ? null : "The sound didn't change"); case Back.Kind.Brightness: return new(s, Pc.SetBrightness((double)s.Was!) ? null : "The brightness didn't change");
            case Back.Kind.Dark: { var (d, b) = ((bool, bool))s.Was!; return new(s, Pc.SetDarkMode(d, b) ? null : "Dark mode didn't change"); } case Back.Kind.Awake: { var (w, u) = ((bool, DateTime?))s.Was!; var left = u - DateTime.Now; On.Ui(() => Pc.SetKeepAwake(w && !(left <= TimeSpan.Zero), left)); return new(s); }
            case Back.Kind.Timer: { var a = (Alarm)s.Was!; if (FocusTimer.EndsAt is not { } e || a.Ends is not { } was || Math.Abs((e - was).TotalSeconds) > 2) return new(s, $"The {s.Name.ToLowerInvariant()} is over or was changed since, so I left it"); On.Ui(() => { FocusTimer.Stop(); FocusTimer.Minutes = a.Dial; return 0; }); return new(s, More: a.Before ? "The one before it is gone" : ""); }
            case Back.Kind.Reminder: { int n = (int)s.Was!; return On.Ui<Back.Result>(() => { if (AgendaDesk.Shared.Agenda[n]?.Open != true) return new(s, $"The {s.Name.ToLowerInvariant()} is over already"); AgendaDesk.Shared.Cancel(n); return new(s, AgendaDesk.Shared.Agenda[n]?.Open == true ? "The list couldn't be saved, so it is still there" : null, More: s.Did.Split(": ", 2)[^1]); }); }
            default: return new(s, "I can't take that back");
        } } catch (Exception e) { Note("turning back: " + e.GetType().Name); return new(s, "Something didn't work with " + (s.Name.Length > 0 ? s.Name : "it")); }
    }
    /// Brings the window to the front in which it happened, and reads it, because Guard judges by what was read last. Null when it is there.
    static string? Reach(Back.Step s) {
        var h = s.Window; if (!Native.IsWindow(h) || Native.Pid(h) != s.Pid) return "closed"; if (Hands.Enter(h) is Guard.Say.Never no) return no.Why;
        Hands.GiveWay(); if (!Native.Front(h) || Native.GetForegroundWindow() != h) return $"{s.Name} did not come to the front"; H.Look(); return H.Same && H.At.H == h ? null : $"{s.Name} did not come to the front";
    }
    static bool Key(string k) => Pc_.Do(new(k, "key", k)).ok;
    static Back.Result Tabs(Back.Step s, Func<bool> go) {
        if (Reach(s) is { } bad) return new(s, bad == "closed" ? $"The window of {s.Name} is closed, so {(s.N == 1 ? "its tab stays" : "its tabs stay")} closed" : bad); var h = s.Window; int came = 0;
        for (int i = 0; i < s.N && go(); i++) {
            // The browser may open one in another of its windows. Anything else in front means that you are somewhere else now.
            if (Native.GetForegroundWindow() is var f && f != h) { if (Native.Pid(f) != s.Pid) break; h = f; H.Look(); } var was = H.Stands(true); if (!Key("ctrl+shift+t")) break;
            for (int k = 0; k < 40; k++) { Thread.Sleep(40); var now = H.Stands(true); if (now.H != was.H || now.Title != was.Title || now.Url != was.Url || now.Loading && !was.Loading) { came++; break; } } Thread.Sleep(120);
        }
        return came > 0 ? new(s, N: came) : new(s, "No tab came back");
    }
    static Back.Result Untype(Back.Step s, Func<bool> go) {
        if (Reach(s) is { } bad) return new(s, bad == "closed" ? $"The window of {s.Name} is closed, so my text stays" : bad); var t = (Back.Typed)s.Was!; if (t.After == t.Before) return new(s); Thread.Sleep(60); var (id, now) = H.Held; if (Back.Blocks(t, id, now) is { } why) return new(s, why);
        string read(string was) { for (int i = 0; i < 8; i++) { Thread.Sleep(40); if (H.Held is var (d, x) && d == t.Field && x != null && Back.Flat(x) is var y && y != was) return y; } return was; }
        // One ctrl+z takes back a letter in one app and a whole paragraph in another. So it looks after each, and stops exactly where it was before.
        var at = t.After; int n = 0; var u = Back.Undone.More; while (u == Back.Undone.More && n < 40 && go()) { if (Native.GetForegroundWindow() != s.Window || H.Held.Id != t.Field || !Key("ctrl+z")) break; n++; var next = read(at); u = Back.Look(t, at, next); at = next; } if (u == Back.Undone.Done) { if (H.Caret == null) H.Return(null); return new(s); }          // the old words come back marked, and the next letter would write over them
        for (; n > 0 && at != t.After && go() && Native.GetForegroundWindow() == s.Window && H.Held.Id == t.Field && Key("ctrl+y"); n--) at = read(at); return new(s, at == t.After ? $"{s.Name} can't take back only my text, so it stays" : "Only a part of my text could be taken back");
    }
    static Back.Result Unfile(Back.Step s, Filed m) {
        if (m.From.Length == 0) { try { Directory.Delete(m.To, false); return new(s); } catch { return new(s, $"The folder “{s.Name}” isn’t empty, so it stays"); } }          // only one that Blinky made itself, and only while nothing is in it
        if (m.To.Length == 0) return new(s, Unbin(m.From) ? null : $"“{s.Name}” didn't come back. Look in the Recycle Bin"); if (FileDesk.Last is not { } l || l.From != m.From || l.To != m.To) return new(s, $"Something else was moved after “{s.Name}”, so it stays");          // undo only knows the last one
        FileDesk.Job = m.Job; var (ok, say) = FileDesk.Act("undo", null, ""); return new(s, ok && Exists(m.From) ? null : say);
    }
    /// Out of the Recycle Bin, as "Restore" in it does. True only when it is really back where it was, and nothing there is replaced.
    static bool Unbin(string p) {
        if (Exists(p)) return false; var t = new Thread(() => {
            try {
                dynamic sh = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!; string dir = Path.GetDirectoryName(p)!, name = Path.GetFileName(p), bare = Path.GetFileNameWithoutExtension(p); dynamic? best = null; DateTime at = default;          // Windows may hide the ending of the name
                foreach (dynamic i in sh.NameSpace(10).Items()) { string n = i.Name; if (!n.Equals(name, StringComparison.OrdinalIgnoreCase) && !(n.Equals(bare, StringComparison.OrdinalIgnoreCase) && Path.GetExtension((string)i.Path).Equals(Path.GetExtension(p), StringComparison.OrdinalIgnoreCase))) continue; if (!dir.Equals(i.ExtendedProperty("System.Recycle.DeletedFrom") as string, StringComparison.OrdinalIgnoreCase)) continue; var d = i.ExtendedProperty("System.Recycle.DateDeleted") is DateTime x ? x : default; if (best == null || d > at) { best = i; at = d; } }
                if (best == null) return; best.InvokeVerb("undelete"); for (int i = 0; i < 60 && !Exists(p); i++) Thread.CurrentThread.Join(50);
            } catch (Exception slip) { Slips.Note(slip); }
        }) { IsBackground = true, Name = "restore" }; t.SetApartmentState(ApartmentState.STA); t.Start(); t.Join(12000); return Exists(p);
    }
}
