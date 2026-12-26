// Back: "take it back". It remembers for a short while what each request changed on the PC, and decides what can be taken back, in which order, and what is said about it.
// It touches nothing itself: the app looks, acts and tells this how it went, see Helper.Back. Only in memory, never on the disk: the last ten requests, for fifteen minutes.
// Layouts, at the end: which open window a name means, and where two windows go that share a screen.
namespace Blinkline;

public sealed class Back {
    /// Stays: it can't be taken back. That is said, not hidden.
    public enum Kind { Tabs, Text, Volume, Mute, Brightness, Dark, Awake, Place, File, Timer, Reminder, Stays }
    /// One thing that was done. Name: the app, the file, or for Stays the whole sentence about it. Was: what is needed to put it back.
    public sealed record Step(Kind Kind, string Name = "") {
        public int N { get; init; } = 1; public nint Window { get; init; } public uint Pid { get; init; } public object? Was { get; init; }
        /// In a few words, such as "minimized Notepad". Empty: it follows from the kind.
        public string Did { get; init; } = "";
        /// Quiet: only worth a word when nothing came back. Small: a click or a key whose effect nobody knows. Many of them are only counted.
        public bool Quiet { get; init; } public bool Small { get; init; }
        public bool Turns => Kind != Kind.Stays;
    }
    /// A text that was typed: the field, and what stood in it before and after. Fresh: it took the place of what was there.
    public sealed record Typed(string Field, string Before, string After, string Text, bool Fresh = false);
    /// How it went. Bad: why it stayed. N: how many of several came back. More: something to add.
    public sealed record Result(Step S, string? Bad = null, int N = -1, string More = "");
    public sealed record Request(string Asked, DateTimeOffset At) {
        public List<Step> Steps { get; init; } = [];
        /// The last thing first: a window that was moved and then hidden comes back before it goes to its old place.
        public IEnumerable<Step> Order => Enumerable.Reverse(Steps);
    }
    public const int Most = 10; public static readonly TimeSpan Keeps = TimeSpan.FromMinutes(15);
    readonly List<Request> all = []; readonly Lock gate = new(); bool shut;

    // MARK: remembering

    /// A new request begins. What comes now is no part of the last one, even if the words are the same.
    public void Next() { lock (gate) shut = true; }
    /// Forgets what is too old. True: something is left.
    public bool Tidy(DateTimeOffset now) { lock (gate) { all.RemoveAll(r => now - r.At > Keeps); while (all.Count > Most) all.RemoveAt(0); return all.Count > 0; } }
    Request? Newest(DateTimeOffset now) { Tidy(now); return all.LastOrDefault(); }
    /// Called when a step really worked. asked: the request it belongs to.
    public void Add(string asked, Step s, DateTimeOffset now) { lock (gate) {
        var r = Newest(now); if (r == null || shut || r.Asked != asked) { all.Add(r = new(asked, now)); shut = false; } else all[^1] = r = r with { At = now };
        var l = r.Steps; int i;
        switch (s.Kind) {
            case Kind.Tabs when l.Count > 0 && l[^1] is { Kind: Kind.Tabs } t && t.Window == s.Window: l[^1] = t with { N = t.N + s.N }; break;
            case Kind.Text when l.Count > 0 && l[^1] is { Kind: Kind.Text, Was: Typed a } && s.Was is Typed b && a.Field == b.Field && a.After == b.Before: l[^1] = s with { Was = b with { Before = a.Before, Fresh = a.Fresh || b.Fresh } }; break;          // two halves of one text. Many apps take both back at once
            // Only what was there before the whole request counts, not what was there in between.
            case Kind.Volume or Kind.Mute or Kind.Brightness or Kind.Dark or Kind.Awake when l.Any(x => x.Kind == s.Kind): break;
            case Kind.Place when l.Any(x => x.Kind == s.Kind && x.Window == s.Window): break;
            case Kind.Timer when (i = l.FindIndex(x => x.Kind == s.Kind)) >= 0: l[i] = s; break;
            case Kind.Stays when !s.Small && l.Contains(s): break;
            default: l.Add(s); break;
        }
        Tidy(now);
    } }
    /// Has the request that is under way done anything yet?
    public bool Began { get { lock (gate) return !shut && all.Count > 0; } }
    /// The text that this request typed last, when nothing else was done since. A key that comes next may change it or send it.
    public Typed? Typing(string asked, nint window) { lock (gate) return !shut && all.LastOrDefault() is { } r && r.Asked == asked && r.Steps.LastOrDefault() is { Kind: Kind.Text } s && s.Window == window ? s.Was as Typed : null; }
    /// A key changed the same text, for example a new line. It goes away together with it.
    public void Grows(string asked, nint window, string now) { lock (gate) if (Typing(asked, window) is { } t) all[^1].Steps[^1] = all[^1].Steps[^1] with { Was = t with { After = now } }; }
    /// What was typed in this window has gone out, so there is nothing to undo in its field.
    public void Gone(string asked, nint window) { lock (gate) if (!shut && all.LastOrDefault() is { } r && r.Asked == asked) r.Steps.RemoveAll(s => s.Kind == Kind.Text && s.Window == window); }
    /// These were taken back in another way.
    public void Drop(Predicate<Step> f) { lock (gate) { foreach (var r in all) r.Steps.RemoveAll(f); all.RemoveAll(r => r.Steps.Count == 0); } }

    // MARK: taking back

    /// Only the last request counts. If nothing of it comes back, an older one isn't taken instead without a word.
    public bool Can(DateTimeOffset now) { lock (gate) return Newest(now)?.Steps.Any(s => s.Turns) == true; }
    /// The last request, which is forgotten with this. So saying it again goes one further back.
    public Request? Take(DateTimeOffset now) { lock (gate) { var r = Newest(now); if (r == null) return null; all.RemoveAt(all.Count - 1); shut = true; return r; } }
    /// It was stopped in the middle: the rest can still be taken back.
    public void Return(Request r, IEnumerable<Step> left, DateTimeOffset now) { var l = left.ToList(); if (l.Any(s => s.Turns)) lock (gate) { all.Add(new(r.Asked, now) { Steps = l }); shut = true; } }
    /// The words of the request that would be taken back. Empty: there is none.
    public string Asked(DateTimeOffset now) { lock (gate) return Can(now) ? Newest(now)!.Asked : ""; }
    /// What would be taken back, such as "closed 5 tabs in Edge". Empty: nothing.
    public string Last(DateTimeOffset now) { lock (gate) return Newest(now) is { } r ? Words(r) : ""; }
    public static string Words(Request r) {
        var l = r.Steps.Where(s => s.Turns).GroupBy(s => s.Kind is Kind.Place or Kind.Text or Kind.Tabs ? s.Kind.ToString() : s.ToString()).Select(g => g.Count() > 1 && g.Key == nameof(Kind.Place) ? $"changed {g.Count()} windows" : g.Key == nameof(Kind.Tabs) ? Tabs(g) : Done(g.First())).Distinct().ToList();
        static string Tabs(IEnumerable<Step> g) { int n = g.Sum(s => s.N); return (n == 1 ? "closed a tab" : $"closed {n} tabs") + In(g.First().Name); }
        return l.Count <= 2 ? string.Join(", ", l) : $"{l[0]}, {l[1]} and {l.Count - 2} more";
    }
    static string In(string app) => app.Length == 0 ? "" : " in " + app;
    static string Done(Step s) => s.Did.Length > 0 ? s.Did : s.Kind switch { Kind.Text => "typed a text" + In(s.Name), Kind.Volume => "changed the volume", Kind.Mute => s.Was is true ? "turned the sound on" : "muted the sound", Kind.Brightness => "changed the brightness", Kind.Dark => "changed dark mode", Kind.Awake => "changed keep awake", Kind.Place => "changed the window of " + s.Name, Kind.File => $"changed “{s.Name}”", _ => "set a " + s.Name.ToLowerInvariant() };

    /// What is said afterwards: a short line, which is also spoken, and what stayed and why.
    public static (string Line, string Facts) Say(IReadOnlyList<Result> l) {
        List<(string say, string more)> good = []; var ok = l.Where(r => r.S.Turns && r.Bad == null).ToList();
        foreach (var g in ok.GroupBy(r => r.S.Kind is Kind.Timer or Kind.Reminder ? r.S.Name : r.S.Kind.ToString())) {
            var s = g.First().S; int n = g.Count(), had = g.Sum(r => r.S.N), came = g.Sum(r => r.N < 0 ? r.S.N : r.N); var more = string.Join("\n", g.Select(r => r.More).Where(x => x.Length > 0).Distinct());
            good.Add(s.Kind switch {
                Kind.Tabs => (had == 1 ? "The tab is back" : came < had ? $"{came} of {had} tabs are back" : "Tabs are back", had > 1 && came == had ? $"{had} tabs{In(s.Name)}" : more), Kind.Text => (s.Was is Typed { Before.Length: > 0 } t && !t.After.Starts(t.Before) ? "The text is as before" : "The text is gone again", more),
                Kind.Volume => (s.Was is (double v, bool _) ? $"Volume is back at {Math.Round(v * 100)}%" : "The volume is as before", more), Kind.Mute => (s.Was is true ? "Muted again" : "Sound is on again", more), Kind.Brightness => (s.Was is double b ? $"Brightness is back at {Math.Round(b * 100)}%" : "The brightness is as before", more),
                Kind.Dark => (s.Was is (true, _) ? "Dark mode again" : "Light mode again", more), Kind.Awake => (s.Was is (true, _) ? "Awake is on again" : "Awake is off again", more), Kind.Place => (n == 1 ? $"{s.Name} is back as it was" : "Windows are back in place", more),
                Kind.File => (n == 1 ? "The file is back" : $"{n} files are back", n == 1 ? $"“{s.Name}”" : more), _ => (n == 1 ? s.Name + " cancelled" : $"{n} {s.Name.ToLowerInvariant()}s cancelled", more)
            });
        }
        List<string> f = good.Count > 1 ? [.. good.Select(g => g.say), .. good.Where(g => g.more.Contains(' ') && !g.say.StartsWith("Tabs")).Select(g => g.more)] : [.. good.Select(g => g.more)]; var bad = l.Where(r => r.S.Turns && r.Bad != null).Select(r => r.Bad!).ToList(); f.AddRange(bad);
        // What stayed is told in the order it was done.
        var stays = l.Reverse().Select(r => r.S).Where(s => !s.Turns).ToList(); var loud = stays.Where(s => !s.Quiet).ToList(); if (loud.Count == 0 && good.Count == 0 && bad.Count == 0) loud = [.. stays.TakeLast(2)]; int small = loud.Count(s => s.Small);
        f.AddRange(loud.Where(s => !s.Small || small < 3).Select(s => s.Name)); if (small > 2) f.Add($"{small} clicks and keys stay as they are");
        return (good.Count switch { 0 => bad.Count > 0 ? "I couldn't take it back" : "Nothing I can take back", 1 => good[0].say, _ => "Taken back" }, string.Join("\n", f.Where(x => x.Length > 0).Distinct().Take(5)));
    }

    // MARK: what was asked

    /// Plain: "undo" and "undo that" also belong to the app in front, when Blinky itself has nothing to take back.
    public enum Ask { No, Plain, Clear }
    const string it = "(?:it|this|that|them|these|those|all of (?:it|that|them)|everything|(?:the |your )?last (?:one|thing|step|action|change|request)(?: you did)?|(?:what|everything|all) (?:you|u)(?: ?ve| have)?(?: just)? (?:did|done))", small = "^(?:(?:no|nope|oh|oops|ups|sorry|wait|stop|arre|arey|are|nahi|nahin|blinky|please|hey) )*";
    public static Ask Asks(string t) {
        var s = Phrases.Plain(Reflex.Tidy(t)).Put(small, ""); bool full(string p) => Letters.Full(p, s) != null; if (full("undo(?: (?:this|that|it))?")) return Ask.Plain;
        return full($"take (?:{it} back|back {it})(?: again)?") || full($"(?:undo|reverse|revert) {it}") || full("(?:(?:isko|usko|isse|ise|ye|yeh|wo|woh|sab|sab kuch) )?[wv][ao]+pa?s (?:karo|kar do|kar de|kar dijiye|lo|le lo)") || full("(?:(?:ye|yeh|wo|woh) )?galti se (?:ho|kar) (?:gaya|gya|gayi|diya)(?: (?:hai|tha))?")
            || full("(?:(?:इसे|इसको|उसे|उसको|ये|यह|वो|वह|सब) )?(?:वापस|वापिस) (?:करो|कर दो|कर दे|लो|ले लो)") || full("(?:(?:ये|यह|वो|वह) )?(?:गलती|ग़लती) से हो (?:गया|गयी|गई)(?: है)?") ? Ask.Clear : Ask.No;
    }

    // MARK: what a step leaves behind

    public static bool Browser(string program) => Rx.Hit("^(chrome|msedge|brave|firefox|opera|vivaldi|arc|chromium|zen|thorium)$", program);
    /// An empty new tab. Browsers don't keep those, so ctrl+shift+t would bring back an older one instead.
    public static bool Blank(string url) => Rx.Hit(@"^(about:(blank|newtab|home|privatebrowsing)|\w+://(newtab|new-tab-page|startpage)\b|https://ntp\.msn\.com/)", url.Trim());
    /// Keys that only look, move the cursor or copy.
    const string idle = @"^((shift\+)?tab|escape|((ctrl|shift)\+)*(left|right|home|end|pageup|pagedown)|(shift\+)?(up|down)|ctrl\+(shift\+)?tab|ctrl\+[acflyz=\-0-9]|ctrl\+shift\+[cz]|ctrl\+insert|alt\+(tab|left|right|d)|f5|f6|f11|(alt\+|win\+)?printscreen|shift\+win\+s|win\+tab|win|win\+[sqeriax]|ctrl\+escape)$";
    static Step Stays(string s, bool quiet = false, bool small = false) => new(Kind.Stays, s) { Quiet = quiet, Small = small };
    static string Nice(Combo c) => (c.Ctrl ? "Ctrl+" : "") + (c.Alt ? "Alt+" : "") + (c.Shift ? "Shift+" : "") + (c.Win ? "Win+" : "") + Letters.Capital(c.Key == "forwarddelete" ? "delete" : c.Key);
    /// Judged by what is known before the step. Null: it leaves nothing. what: the keys, the name of the control, or what is opened, with :// for a page. yes: what Guard asked about. sends: it goes to another assistant.
    /// hidden: a private window, whose tabs nobody can bring back. blank: an empty tab. strip: the control is up where a browser has its tabs.
    public static Step? Left(string name, string what, string role, string app, string program, Guard.Kind? yes = null, bool sends = false, bool hidden = false, bool blank = false, bool strip = false) {
        string q = $"“{what.Upto(40)}”"; bool web = Browser(program); Step tab() => hidden ? Stays("A private tab can't come back") : blank ? Stays("The empty tab stays closed", true) : new(Kind.Tabs, app);
        if (yes == Guard.Kind.Send || sends) return Stays("The message was sent, that stays"); if (yes == Guard.Kind.Run) return Stays("What I started or ran stays"); if (yes != null && what.Length > 0 && name is "click" or "key" or "menu") return Stays((name == "key" ? Combo.Of(what) is { } y ? Nice(y) : what : q) + " was confirmed, that stays");
        switch (name) {
            case "key": {
                if (Combo.Of(what) is not { } c) return null; var k = (c.Ctrl ? "ctrl+" : "") + (c.Alt ? "alt+" : "") + (c.Shift ? "shift+" : "") + (c.Win ? "win+" : "") + c.Key; if (web && k is "ctrl+w" or "ctrl+f4") return tab(); if (Rx.Hit(idle, k)) return null;
                if (Rx.Hit(@"^(ctrl\+(shift\+)?(w|f4)|alt\+f4|ctrl\+q)$", k)) return Stays($"What I closed{In(app)} stays closed"); if (k is "ctrl+t" or "ctrl+shift+t") return Stays("The new tab stays open", true); if (k is "ctrl+n" or "ctrl+shift+n") return Stays("The new window stays open", true); if (k is "win+d" or "win+m") return Stays("Say “show desktop” again for the windows", true);
                if (c.Key == "return") return Stays($"What I entered{In(app)} stays", small: true); if (k is "ctrl+v" or "ctrl+shift+v" or "shift+insert") return Stays($"What I pasted{In(app)} stays"); if (program == "explorer" && k is "forwarddelete" or "delete" or "ctrl+d" && !role.StartsWith("text")) return Stays("What I deleted is in the Recycle Bin"); return Stays($"{Nice(c)} was pressed, that stays", small: true);
            }
            case "click" or "menu": {
                var t = Guard.Bare(what); if (web && (Rx.Hit("^close (this )?tab$", t) || strip && Rx.Hit("^close$", t))) return hidden ? tab() : new(Kind.Tabs, app); if (Rx.Hit("^(close( this whole window.*| window| all.*)?|exit|quit.*)$", t) && (name == "menu" || t.Contains("window"))) return Stays($"What I closed{In(app)} stays closed");
                if (role is "tab" or "taskbar item" or "menu button" || role.StartsWith("text")) return null; return Stays(what.Trim().Length == 0 ? $"A click{In(app)} stays" : $"The click on {q} stays", role is "link" or "row", role is not ("link" or "row"));
            }
            case "type": return Stays($"What I typed{In(app)} stays"); case "drag": return Stays("What I dragged stays where it is"); case "open": return Stays(what.Contains("://") ? "The page stays open" : $"{what.Put("^Opening ", "").Upto(40)} stays open", true); default: return null;
        }
    }
    /// The same for what is done at once. Null: it leaves nothing, or the app has what it was like before.
    public static Step? Left(Move m) => m.Kind switch { "app" => Stays(m.Arg + " stays open", true), "web" => Stays("The page stays open", true), "note" => Stays("The note stays in your notes"), "quit" => Stays(m.Arg + " stays closed"), "media" => Stays("The music stays as it is", true), "power" => Stays("The power setting stays"), _ => null };
    /// A window that was closed as a whole.
    public static Step Shut(string app, string program) => Stays(Browser(program) ? $"The window of {app} stays closed" : app + " stays closed");
    /// A value from before. Null: nobody could read it. same: it was like that already.
    public static Step Value(Kind k, object? was, bool same, string did) => was == null ? Stays("I don't know how it was before, so it stays") : same ? Stays("It was like that before", true) : new(k) { Was = was, Did = did };

    // MARK: ctrl+z for a text

    /// Every kind of line end is the same, and empty lines at the end don't count: a field adds and drops them by itself.
    public static string Flat(string s) => s.Replace("\r\n", "\n").Replace('\r', '\n').TrimEnd();
    /// Is the text there? By its end, letters only, as after typing.
    public static bool Has(string now, string text) { var e = Text.Clean(text).Suf(14); return e.Length > 0 ? Text.Clean(now).Contains(e) : now.Contains(text.Trim()); }
    /// May ctrl+z be pressed for it? Null: yes. Else why not. If anything else in the field changed since, ctrl+z would take back that and not the text.
    public static string? Blocks(Typed t, string field, string? now) => field != t.Field ? "Another field is active now, so my text stays" : now == null ? "I can't see my text there, so it stays" : !Has(now, t.Text) ? "My text isn't there any more" : Flat(now) != t.After ? "The text there has changed since, so mine stays" : null;
    public enum Undone { Done, More, Stuck, TooFar }
    /// After each ctrl+z: is it as before, or is there more to do? TooFar: something went away that was there before my text.
    public static Undone Look(Typed t, string was, string now) => now == t.Before ? Undone.Done : now == was ? Undone.Stuck : !t.Fresh && now.Length < t.Before.Length ? Undone.TooFar : Undone.More;
}

public static class Layouts {
    public static bool This(string n) => Letters.Full("|this|this (?:one|window|app|page)|the (?:current )?window|current window", n) != null;
    /// Words for something inside a window. Only an app that is called exactly that can be meant with them.
    static readonly HashSet<string> inside = ["image", "images", "picture", "pictures", "photo", "photos", "text", "title", "logo", "chart", "graph", "table", "box", "button", "shape", "arrow", "line", "slide", "column", "row", "menu", "sidebar", "panel", "icon", "heading", "header", "footer", "video", "cursor", "bar", "list", "card", "file", "folder", "page", "tab", "note", "word", "caption", "map", "clock", "camera", "it", "that", "he", "she", "they", "we", "you", "who", "what", "there", "here", "one", "ones", "go", "turn", "then", "now", "look", "no", "not", "yes", "nothing", "everything", "something", "all", "both", "and", "the", "from", "your", "my", "is", "are", "was", "s", "just", "more", "time", "days", "new", "open"];
    /// Which of the open windows a name means, the front one first. Whole words only: "go" is not Google Chrome. not: one that is taken already.
    public static int? Pick(string name, IReadOnlyList<(string App, string Program, string Title)> open, int not = -1) {
        var q = AppNames.Clean(name); var w = Aim.Words(name); if (Letters.Count(q) < 2 || w.Length is 0 or > 5) return null; int? one(Func<(string App, string Program, string Title), bool> f) { for (int i = 0; i < open.Count; i++) if (i != not && f(open[i])) return i; return null; }
        if ((one(o => AppNames.Clean(o.App) == q || o.Program == q) ?? one(o => AppNames.Short(o.App) == q || AppNames.Known(name, o.App))) is { } sure) return sure; if (w.All(inside.Contains) || w[0] is "it" or "what" or "that" or "who" or "there" or "he" or "she") return null; int n = Letters.Count(q);
        bool within(string s) { var l = Aim.Words(s); return Enumerable.Range(0, Math.Max(0, l.Length - w.Length + 1)).Any(i => l.Skip(i).Take(w.Length).SequenceEqual(w)); }
        return (n > 2 ? one(o => within(o.App)) : null) ?? (n > 3 ? one(o => AppNames.Clean(o.App).Begins(q) || AppNames.Short(o.App).Begins(q)) : null) ?? (n > 2 ? one(o => within(o.Title)) : null) ?? (n > 4 ? one(o => AppNames.Far(q, AppNames.Clean(o.App)) < 2 || AppNames.Far(q, AppNames.Short(o.App)) < 2) : null);
    }
    public readonly record struct Area(double X, double Y, double W, double H);
    /// The two halves of a screen. Together they are exactly as wide as it is.
    public static (Area Left, Area Right) Halves(Area a) { var w = Math.Floor(a.W / 2); return (a with { W = w }, new(a.X + w, a.Y, a.W - w, a.H)); }
    /// Some windows don't get as small as they should. Then they move, so that nothing of them is outside.
    public static (double X, double Y) Inside(Area w, Area work) => (Math.Max(work.X, Math.Min(w.X, work.X + work.W - w.W)), Math.Max(work.Y, Math.Min(w.Y, work.Y + work.H - w.H)));
}
