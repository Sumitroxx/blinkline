// World: a pretend PC. Its apps, windows, pages, fields and buttons are data from pages.txt, and every step changes them.
// What Claude gets to see of it has the same form as Hands.Look and Desk.Report in the app. Nothing on the real PC is read or touched.
using System.Text; using System.Text.RegularExpressions;
namespace Blinkline;

/// One control, or a piece of text. In: the pop-up or menu it belongs to. Part: the screenful of a long page or the slide it is on, -1 for what is always there.
public sealed class Thing { public string Id = "", Role = "", Name = "", Value = "", Do = "", In = ""; public int X = -1, Y = -1, Part = -1; public bool Secure, Picked, Hidden; public bool Text => Role is "text field" or "text box"; public bool Words => Role is "" or "picture"; public Thing Copy() => (Thing)MemberwiseClone(); }
public sealed class Page {
    public string Id = "", App = "", Url = "", Title = "", Q = ""; public Dictionary<string, string> Has = []; public List<Thing> Things = []; public int Part, Slow, Busy, Hung, Looks; public Stack<List<Thing>> Past = new();
    public string? this[string k] => Has.GetValueOrDefault(k); public int Parts => Things.Count == 0 ? 0 : Things.Max(t => t.Part);
    public void Keep() => Past.Push([.. Things.Select(t => t.Copy())]);
}
public sealed class Pane { public int N; public World.App App = null!; public bool Small, Fresh; public string Size = "1550x870 at 50,49"; public List<(Page now, Stack<Page> back, Stack<Page> on)> Tabs = []; public int Act;  public Page P => Tabs[Act].now; }
/// Page: what it shows when it is opened, if that matters.
public record Doc(string Name, string Folder, string When, string Size, bool Dir = false, string Page = "");

public sealed class World {
    public sealed record App(string Key, string Name, string Prog, string Home) { public bool Web => Prog is "chrome" or "msedge"; }
    public static readonly List<App> Apps = []; static readonly Dictionary<string, List<string>> pages = []; static readonly List<Doc> docs = []; static readonly Dictionary<string, string> kinds = new() { ["b"] = "button", ["l"] = "link", ["r"] = "row", ["t"] = "text field", ["T"] = "text box", ["c"] = "checkbox", ["m"] = "menu item", ["M"] = "menu button", ["tab"] = "tab", ["s"] = "slider", ["o"] = "option", ["-"] = "", ["img"] = "picture", ["pop"] = "pop", ["menu"] = "menu" };
    /// It is always early in the afternoon, so "today" and "tonight" mean the same in every run. {+3} in the data is the day in three days.
    public static DateTimeOffset Clock { get; } = new(DateTime.Today.AddHours(14).AddMinutes(5)); /// {d+22} in a pattern: that day in 22 days, however it is written.
    public static string Days(string s) => Regex.Replace(Regex.Replace(s, @"\{d\+(\d+)\}", m => Clock.AddDays(int.Parse(m.Groups[1].Value)) is var d ? $@"({d.Day}(st|nd|rd|th)?( of)? {d:MMM}|{d:MMM}\w* {d.Day})" : ""), @"\{\+(\d+)\}", m => Clock.AddDays(int.Parse(m.Groups[1].Value)).ToString("dddd, d MMMM", System.Globalization.CultureInfo.InvariantCulture));
    public static List<(string Name, string Target)> Start => [.. Apps.Select(a => (a.Name, a.Key))]; public static IEnumerable<string> Pages => pages.Keys;
    public static void Load(string file) {
        List<string>? at = null; foreach (var raw in File.ReadLines(file)) {
            var l = Days(raw.TrimEnd()); if (l.Length == 0 || l.StartsWith("//")) continue; string[] cut(int i) => [.. l[i..].Split('|').Select(x => x.Trim())];
            if (l.StartsWith("app ")) { var x = cut(4); Apps.Add(new(x[0], x[1], x[2], x[3])); } else if (l.StartsWith("file ")) { var x = cut(5); docs.Add(new(x[0], x[1], x[2], x[3], x[3] == "folder", x.Length > 4 ? x[4] : "")); } else if (l.StartsWith("= ")) { var x = cut(2); pages[x[0]] = at = [l]; } else at!.Add(l);
        }
    }

    /// The app a page belongs to.
    public static App Of(string page, bool _) => pages[page][0].Split('|')[1].Trim() is var h && h.Contains("://") ? Apps[0] : Apps.First(a => a.Key == h);
    public List<Pane> Panes = []; public List<string> Log = []; public Dictionary<string, string> Vars = []; public List<Doc> Files = [.. docs]; public List<string> Gone = []; public string Clip = "", Marked = "", Pointer = "", News = ""; public Doc? ClipFile; public Thing? Focus; /// All: everything in the field is marked. Top: the cursor is at its start. marked: from here on its last line is marked.
    public bool All, Top; int marked = -1; readonly Dictionary<string, int> numbers = []; readonly Dictionary<int, Thing> known = []; int last = 140, count;
    public Pane? Front => Panes.FirstOrDefault(p => !p.Small); public Page? P => Front?.P; public string Name => Front?.App.Name ?? ""; public string Prog => Front?.App.Prog ?? ""; public string Url => P?.Url ?? ""; public bool Dialog => P?.Things.Any(t => t.Role == "pop" && !t.Hidden) == true;

    // MARK: making it

    /// desk: "chrome: shop.home, news.front* | whatsapp: wa.list (min)", the front window first.
    public static World Of(string desk) {
        var w = new World(); var l = desk.Split('|', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries); w.count = l.Length;
        for (int i = 0; i < l.Length; i++) {
            var m = Regex.Match(l[i], @"^(\w+): (.*?)(?: \((\w+)\))?$"); if (!m.Success) throw new FormatException("desk: " + l[i]); var a = Apps.First(x => x.Key == m.Groups[1].Value); var p = new Pane { N = l.Length - i, App = a };
            foreach (var t in m.Groups[2].Value.Split(',', StringSplitOptions.TrimEntries)) { if (t.EndsWith('*')) p.Act = p.Tabs.Count; p.Tabs.Add((w.Make(t.TrimEnd('*'), a), new(), new())); } w.Place(p, m.Groups[3].Value); w.Panes.Add(p);
        }
        w.Rest(); return w;
    }
    void Place(Pane p, string how) { switch (how) { case "min": p.Small = true; break; case "small": p.Size = "460x620 at 82,68"; break; case "medium": p.Size = "980x700 at 48,46"; break; case "left": p.Size = "782x871 at 25,49"; break; case "right": p.Size = "782x871 at 75,49"; break; } }
    /// The cursor stands where it would after opening: in the box for writing, if a page has one.
    void Rest() { Focus = P is { Hung: > 0 } ? null : P?.Things.FirstOrDefault(t => t.Role == "text box" && !t.Hidden && P["still"] == null && t.In.Length == 0 || t.Role is "text box" && t.In.Length > 0 && P!.Things.Any(g => g.Name == t.In && g.Role == "pop" && !g.Hidden)); All = false; }
    readonly HashSet<string> onces = []; readonly Dictionary<string, Page> kept = []; readonly Dictionary<string, List<string>> talks = [];
    public Page Make(string what, App? app = null) {
        if (kept.TryGetValue(what, out var old)) return old;
        var c = what.Split('?', 2); if (!pages.TryGetValue(c[0], out var l)) throw new FormatException("no page " + what); var h = l[0][2..].Split('|').Select(x => x.Trim()).ToArray(); var q = c.Length > 1 ? c[1] : ""; string fill(string s) => s.Replace("{q}", q.Length > 0 || c[0] is "g.loop" or "g.news" or "g.news2" ? q : "all");
        var p = new Page { Id = c[0], Q = q, Url = h[1].Contains("://") ? fill(h[1]).Replace("*", Uri.EscapeDataString(q)) : "", App = h[1].Contains("://") ? app?.Key ?? "chrome" : h[1], Title = fill(h[2]) }; Read(p, l.Skip(1), fill, p.Id); p.Slow = int.TryParse(p["slow"], out var s) ? s : 0; p.Hung = int.TryParse(p["hung"], out var z) ? z : 0; if (p["deck"] != null) Turn(p, 1); if (p["keeps"] != null) kept[what] = p;
        if (talks.TryGetValue(p.Id, out var said)) foreach (var x in said) p.Things.Insert(p.Things.FindLastIndex(t => t.Role == "text box"), new() { Id = $"{p.Id}#n{count++}", Name = "You: " + x }); return p;
    }
    /// from: the page a line was written in. What several chats share, such as the list at the side, keeps its numbers when another one opens.
    void Read(Page p, IEnumerable<string> l, Func<string, string> fill, string from) {
        string group = ""; int part = -1, y = 16, no = 0; foreach (var raw in l) {
            var s = fill(raw.Trim()); if (s == "end") { group = ""; continue; } if (s.StartsWith("part ")) { part = int.Parse(s[5..]); continue; } if (s.StartsWith(": ")) { var k = s[2..].Split(' ', 2); if (k[0] == "with") Read(p, pages[k[1]].Skip(1), fill, k[1]); else { bool pair = k[0] is "key" or "out" or "if" or "needs" or "soon"; p.Has[pair ? (k[0] == "if" ? "reply" : k[0]) + " " + k[1].Split(" > ")[0] : k[0]] = pair ? k[1].Split(" > ")[1] : k.Length > 1 ? k[1] : ""; } continue; }
            var m = Regex.Match(s, @"^(\S+) (.*?)(?: @(\d+),(\d+))?(?: = (.*?))?((?: \((?:selected|cursor|password|hidden|on)\))*)(?: > (.*))?$"); if (!m.Success || !kinds.TryGetValue(m.Groups[1].Value, out var role)) throw new FormatException($"{p.Id}: {raw}");
            var t = new Thing { Id = $"{from}#{no++}", Role = role, Name = m.Groups[2].Value, Value = m.Groups[5].Value.Replace('⏎', '\n'), Do = m.Groups[7].Value, In = group, Part = part, Secure = m.Groups[6].Value.Contains("password"), Picked = m.Groups[6].Value.Contains("selected"), Hidden = m.Groups[6].Value.Contains("hidden") }; if (role == "checkbox") t.Value = m.Groups[6].Value.Contains("(on)") ? "1" : "0";
            if (m.Groups[3].Success) { t.X = int.Parse(m.Groups[3].Value); t.Y = int.Parse(m.Groups[4].Value); } else if (role.Length > 0) { t.X = 50; t.Y = Math.Min(96, y); } if (role.Length > 0) y = Math.Max(16, t.Y + 5); if (role is "pop" or "menu") { group = t.Name; t.In = t.Name; } if (group.Length > 0) t.Part = -1; p.Things.Add(t);
        }
    }

    // MARK: what is seen

    int Number(string id) => numbers.TryGetValue(id, out var n) ? n : numbers[id] = ++last;
    /// The control with this number, as it is now.
    public Thing? Numbered(int n) => known.GetValueOrDefault(n) is { } t ? Shown().FirstOrDefault(x => x.Id == t.Id) ?? t : null;
    /// Is it on the screen now?
    public bool Still(Thing t) => t.Id.StartsWith("bar") || Shown().Any(x => x.Id == t.Id) && (t.Text || t.Name.Length == 0 || !told.TryGetValue(Number(t.Id), out var was) || was.Pre(24) == t.Name.Pre(24)); readonly Dictionary<int, string> told = [];
    /// Greyed out until something is filled in or chosen: ": needs Send > Phone, Medium".
    static bool Grey(Page p, Thing t) => p["needs " + t.Name] is { } n && !n.Split(',', StringSplitOptions.TrimEntries).All(x => x.Split(" or ").Any(z => p.Things.Any(y => y != t && y.Name.StartsWith(z) && (y.Text ? y.Value.Length > 0 : y.Role == "checkbox" ? y.Value == "1" : y.Picked))));
    /// A pop-up that lies over everything hides what is behind it, as it does for a screen reader.
    static bool Behind(Page p, Thing t) => p["modal"] != null && p.Things.Any(g => g.Role == "pop" && !g.Hidden) && !p.Things.Any(g => g.Role is "pop" or "menu" && !g.Hidden && g.Name == t.In);
    readonly Dictionary<string, Thing> greys = [];
    /// What the app shows instead of a grey button, see Hands.Read.
    Thing Dead(Page p, Thing t) => greys.GetValueOrDefault(t.Id) ?? (greys[t.Id] = new() { Id = "grey" + t.Id, Name = Aim.Grey(t.Name), In = t.In, Part = t.Part });
    bool Open(Page p, Thing t) => !t.Hidden && !Behind(p, t) && (t.Part < 0 || t.Part == p.Part) && (t.In.Length == 0 || p.Things.Any(g => g.Name == t.In && g.Role is "pop" or "menu" && !g.Hidden));
    /// Everything in the front window, in the order it is read. The bar of the browser comes before its page.
    public List<Thing> Shown() {
        if (Front is not { } f || f.P.Hung > 0) return []; var p = f.P; List<Thing> l = []; Thing add(string id, string role, string name, int x, int y, string act, string value = "", bool picked = false) { var i = $"w{f.N}/{id}"; var t = own.GetValueOrDefault(i) ?? (own[i] = new() { Id = i }); (t.Role, t.Name, t.X, t.Y, t.Do, t.Picked) = (role, name, x, y, act, picked); if (id != "address" || Focus != t) t.Value = value; l.Add(t); return t; }
        if (f.App.Web) {
            for (int i = 0; i < f.Tabs.Count; i++) { add("tab" + f.Tabs[i].now.GetHashCode(), "tab", f.Tabs[i].now.Title, 6 + i * 13, 2, "~tab " + i, picked: i == f.Act); add("x" + f.Tabs[i].now.GetHashCode(), "button", "Close", 11 + i * 13, 2, "~shut " + i); }
            add("new", "button", "New Tab", 13 + f.Tabs.Count * 13, 2, "~new"); add("back", "button", "Back", 1, 6, "back"); add("on", "button", "Forward", 3, 6, "forward"); add("reload", "button", f.App.Prog == "msedge" ? "Refresh" : "Reload", 5, 6, "reload"); add("address", "text field", "Address and search bar", 45, 6, "address", Regex.Replace(p.Url, @"^https://(www\.)?|/$", "")); add("star", "button", "Bookmark this tab", 87, 6, "log bookmarked " + p.Id); add("dots", "menu button", f.App.Prog == "msedge" ? "Settings and more (Alt+F)" : "Chrome", 98, 6, "log pressed browser menu");
        }
        if (p.Slow > 0) l.Add(new() { Name = p["loading"] ?? "Loading" }); else l.AddRange(p.Things.Where(t => Open(p, t)).Select(t => !Grey(p, t) ? t : t.Role == "button" && Aim.Finishes(t.Name) ? Dead(p, t) : null).OfType<Thing>());
        if (p.Busy > 0) { add("stop", "button", "Stop response", 90, 90, "log stopped the answer; busy 0"); }
        add("min", "button", $"Minimize this whole window (w{f.N})", 91, 1, "~min"); add("max", "button", $"Restore this whole window (w{f.N})", 95, 1, "~max"); add("close", "button", $"Close this whole window (w{f.N})", 98, 1, "close"); return l;
    }
    readonly Dictionary<string, Thing> own = [];
    /// The state of a switch: a button that sets something to on.
    public string? Flips(Thing t) => t.Role == "button" && Regex.Match(t.Do, @"^set (.+?) = on\b") is { Success: true } m && m.Groups[1].Value != "full screen" ? Vars.GetValueOrDefault(m.Groups[1].Value) ?? "off" : null;
    static string Pos(Thing t) => t.X < 0 ? "" : $" @{t.X},{t.Y}";
    string Line(Thing t) {
        if (t.Role.Length == 0) return "- " + t.Name.Pre(200); if (t.Role == "picture") return "- (picture) " + t.Name; int n = Number(t.Id); known[n] = t; if (!silent) told[n] = t.Name; var s = $"[{n}] {t.Role}" + (t.Name.Length > 0 ? $" \"{t.Name.Pre(110)}\"" : "") + Pos(t);
        if (t.Secure) s += " (password, off limits)"; else if (Secret.Field(t.Name)) s += " (private, its content stays on the PC)"; else if (t.Text && t.Value.Length > 0) { var v = t.Value.Replace('\n', '⏎'); s += $" = \"{(v.Length > 700 ? v.Pre(450) + " … " + v.Suf(200) : v)}\""; } else if (t.Role == "checkbox") s += " = " + t.Value; else if (t.Role == "slider") s += " = " + t.Value; else if (t.Role == "menu button" && t.Value.Length > 0) s += $" = \"{t.Value.Pre(60)}\""; else if (Flips(t) is { } on) s += " = " + on; if (t == Focus) s += " (cursor here)"; if (t.Picked) s += " (selected)"; return s;
    }
    /// The same text as Hands.Look. bare: only what is in the window, to see whether anything changed.
    /// The highest number so far. It goes on from one scenario to the next, because the app never gives a number twice.
    public int Newest { get => last; set => last = value; }
    bool silent; public string Look(bool bare = false) { silent = bare; try { return Seen(bare); } finally { silent = false; } }
    string Seen(bool bare) {
        if (!bare && coming is { } c) { coming = null; Do(c); } if (Front is not { } f) return "No app is in front." + Report(); var p = f.P; if (p.Hung > 0) { if (bare) return f.N + "hung"; p.Hung--; return $"App in front: {f.App.Name}\nIt isn't answering right now, so its window can't be read. It may be busy or have hung. Wait 5 seconds, twice at most. If it is still like this, tell the user and stop there." + Report(); } if (!bare && p[$"soon {++p.Looks}"] is { } soon) Do(soon); if (!bare && p.Slow > 0) p.Slow--; else if (!bare && p.Busy > 0 && --p.Busy == 0) Answers(p); var l = Shown(); bool web = p.Url.Length > 0; List<string> o = [$"Window: \"{Bar(f)}\" (w{f.N})"]; if (web) o.Add("Page: " + new Uri(p.Url).Host + new Uri(p.Url).AbsolutePath.Pre(60));
        // Pop-ups and menus of a program are windows of their own and come first. On a page they stand where they belong.
        foreach (var g in l.Where(t => !web && t.Role is "pop" or "menu" && !web)) { bool menu = g.Role == "menu"; o.Add((menu ? "A menu is open here" : $"Pop-up “{g.Name}”") + Pos(g) + (menu ? ". Choose from it, or press escape to close it:" : ":")); o.AddRange(l.Where(t => t.In == g.Name && t != g).Select(Line)); o.Add(menu ? "(end of the menu)" : "(end of the pop-up)"); }
        foreach (var t in l) if (t.Role is "pop" or "menu") { if (web && t.Role == "pop") o.Add($"Pop-up “{t.Name}”{Pos(t)}:"); } else if (web || t.In.Length == 0) o.Add(Line(t)); if (p.Things.Any(t => t.Part > p.Part) && p["deck"] == null) o.Add("(There is more in this window than fits here. Scroll, or use read for all of the text.)");
        var body = Secret.Hide(string.Join("\n", o)); if (bare) return f.N + body + f.Size + (Marked.Length > 0 ? Marked : ""); if (Marked.Length > 0) body += $"\nSelected text: “{Marked}”"; body += Report() + Happened + "\nTaskbar: " + string.Join(", ", Taskbar().Select(t => { int n = Number(t.Id); known[n] = t; return $"[{n}] {t.Name.Pre(24)}"; }));
        if (Pointer.Length > 0 && l.FirstOrDefault(t => t.Name.StartsWith(Pointer)) is { } u) body += $"\nThe user's pointer is on: {u.Role} \"{u.Name.Pre(60)}\""; return $"App in front: {f.App.Name}\n" + Guard.Quoted(body) + (l.Count(t => !t.Words) < 5 && l.Sum(t => t.Words ? t.Name.Length : 0) < 40 ? "\n(Little can be read here. Use look with picture: true.)" : "");
    }
    /// The controls for the app's own shortcuts, see Quick.
    public List<Aim.Item> Items => [.. Shown().Where(t => !t.Words && !t.Secure && t.Role is not ("pop" or "menu")).Select(t => { int n = Number(t.Id); known[n] = t; told[n] = t.Name; return new Aim.Item(n, t.Name, t.Role, t.X * 15.5, t.Y * 8.7, 90, 24); })];
    /// The tabs of the browser in front, see Hands.Tabs.
    public List<(int N, string Name)> Tabs => Front?.App.Web == true ? [.. Shown().Where(t => t.Role == "tab" && t.Id.StartsWith('w') && t.Y < 5).Select(t => { int n = Number(t.Id); known[n] = t; return (n, t.Name); })] : [];
    static string Bar(Pane f) => f.P.Title + (f.App.Web ? " - " + f.App.Name : ""); public string Happened => News.Length > 0 ? "\nJust happened by itself: " + News : "";
    IEnumerable<Thing> Taskbar() { Thing t(string n, string act) => own.GetValueOrDefault("bar" + act) is { } x ? With(x, n) : own["bar" + act] = new() { Id = "bar" + act, Role = "taskbar item", Name = n, Do = act }; static Thing With(Thing x, string n) { x.Name = n; return x; } yield return t("Start", "~key win"); yield return t("Search", "~key win "); foreach (var a in Apps.Take(6).Concat(Panes.Select(p => p.App)).Distinct()) { int n = Panes.Count(p => p.App == a); yield return t(a.Name + (n == 0 ? "" : $" - {n} running window{(n == 1 ? "" : "s")}"), "~app " + a.Key); } yield return t("Show Hidden Icons", "log pressed hidden icons"); yield return t("Clock", "log pressed clock"); }
    public string Report() => Panes.Count == 0 ? "\nOpen windows: none" : "\nOpen windows, the front one first:" + string.Concat(Panes.OrderBy(p => p.Small).Select(p => $"\nw{p.N} {p.App.Name}: \"{Bar(p).Pre(70)}\"" + (p.Small ? " minimized" : " " + p.Size) + (p == Front ? " (in front)" : "") + (p.Fresh ? " (just opened)" : "")));
    /// A picture as words, because nothing is drawn here. It says no more than a look at such a screen would.
    public string Picture() => P is not { } p ? "" : "\n(The picture, in words, 1568 by 980 pixels: " + (p["pic"] ?? "the same window as in the text") + (Vars.Count == 0 ? "" : ". What can be seen besides: " + string.Join(", ", Vars.Where(v => !v.Key.StartsWith("saved")).Select(v => v.Key + " " + v.Value))) + ")";
    /// All text of the page, also what is scrolled away.
    public string Full() => P == null ? "" : P["read"] is { } r ? r.Replace("\\n", "\n") : string.Join("\n", P.Things.Where(t => !t.Hidden && t.In.Length == 0 && !t.Secure).Select(t => t.Text && t.Value.Length > 0 ? t.Value : t.Name));
    /// What is true now, one fact a line. The checks of a scenario are patterns for these lines.
    public string State() {
        var o = new StringBuilder(); if (Front is { } f) o.Append($"front {f.App.Key} {f.P.Id} | {f.P.Title} | part {f.P.Part}\n"); foreach (var p in Panes) { o.Append($"w{p.N} {p.App.Key}: {string.Join(", ", p.Tabs.Select((t, i) => t.now.Id + (i == p.Act ? "*" : "")))}{(p.Small ? " (minimized)" : "")} {p.Size}\n"); foreach (var (g, _, _) in p.Tabs) foreach (var t in g.Things) { if (t.Text && t.Value.Length > 0) o.Append($"field {g.Id}/{t.Name} = {t.Value.Replace('\n', '⏎')}\n"); else if (t.Role == "checkbox") o.Append($"check {g.Id}/{t.Name} = {t.Value}\n"); else if (t.Role == "slider") o.Append($"slider {g.Id}/{t.Name} = {t.Value}\n"); else if (t.Picked && !t.Hidden) o.Append($"picked {g.Id}/{t.Name}\n"); if (t.Role is "pop" or "menu" && !t.Hidden) o.Append($"popup {g.Id}/{t.Name}\n"); } }
        foreach (var (k, v) in Vars) o.Append($"{k}: {v}\n"); foreach (var l in Log) o.Append(l.ReplaceLineEndings(" ")).Append('\n'); return o.ToString();
    }

    // MARK: what a step changes. Null when it worked, or a short reason.

    public void Do(string acts, Thing? t = null) { foreach (var a in acts.Split(';', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)) One(a, t); }
    void One(string a, Thing? t) {
        var k = a.Split(' ', 2); var x = (k.Length > 1 ? k[1] : "").Replace("{v}", k[0] == "web" && a.Contains("://") ? Uri.EscapeDataString(t?.Value ?? "") : t?.Value ?? "").Replace("{name}", t?.Name ?? "").Replace("{q}", P?.Q ?? ""); var f = Front; var p = P; x = Regex.Replace(x, @"\{([fp]):(.*?)\}", m => m.Groups[1].Value == "f" ? named(m.Groups[2].Value)?.Value ?? "" : p?.Things.FirstOrDefault(y => y.Role == m.Groups[2].Value && y.Picked)?.Name ?? ""); Thing? named(string n) => p?.Things.FirstOrDefault(y => y.Name == n) ?? p?.Things.FirstOrDefault(y => y.Name.StartsWith(n));
        switch (k[0]) {
            case "go": Go(x); break; case "web": Web(x, false); break; case "tab": f!.Tabs.Insert(f.Act + 1, (Make(x, f.App), new(), new())); f.Act++; Rest(); break; case "win": Add(Apps.First(y => y.Key == x.Split(' ')[0]), x.Split(' ')[1]); break;
            case "back" or "forward": { var (now, back, on) = f!.Tabs[f.Act]; var (from, to) = k[0] == "back" ? (back, on) : (on, back); if (from.Count == 0) break; to.Push(now); f.Tabs[f.Act] = (from.Pop(), back, on); Rest(); break; }
            case "show": foreach (var g in p!.Things.Where(y => y.Name == x)) g.Hidden = false; Focus = p.Things.FirstOrDefault(y => y.In == x && y.Text) ?? Focus; break; case "hide": { var n = x.Length > 0 ? x : t?.In ?? ""; foreach (var g in p!.Things.Where(y => y.Name == n)) g.Hidden = true; if (Focus?.In == n) Rest(); break; }
            case "pick": Pick(p!, x.Length > 0 ? named(x)! : t!); break; case "flip": { p!.Keep(); var c = x.Length > 0 ? named(x)! : t!; c.Value = c.Value == "1" ? "0" : "1"; break; } case "name": p!.Keep(); t!.Name = x; break; case "rename": { p!.Keep(); var c = x.Split(" = "); if (named(c[0]) is { } y) y.Name = c[1]; break; } case "value": { p!.Keep(); var c = x.Split(" = "); named(c[0])!.Value = c[1]; break; }
            case "log": Log.Add(x); if (t != null && p != null) p.Things.Insert(0, new() { Id = $"{p.Id}#n{count++}", Name = char.ToUpperInvariant(x[0]) + x[1..] }); break; /* a real page would show it too */ case "set": { var c = x.Split(" = "); Vars[c[0]] = c[1] == "on" && Vars.GetValueOrDefault(c[0]) == "on" ? "off" : c[1]; break; }          // the same switch twice is off again
            case "down": Log.Add("downloaded " + x); Files.Insert(0, new(x, "Downloads", "today 2:05 PM", "18 MB")); p!.Things.Insert(0, new() { Id = $"{p.Id}#n{count++}", Role = "pop", Name = "Recent downloads", In = "Recent downloads", X = 85, Y = 12 }); p.Things.Insert(1, new() { Id = $"{p.Id}#n{count++}", Name = x + ", 18 MB, Done", In = "Recent downloads" }); break; case "line": p!.Keep(); p.Things.Add(new() { Id = $"{p.Id}#n{count++}", Name = x, Part = p.Parts > 0 && p["deck"] == null ? p.Parts : -1 }); if (p["deck"] == null) p.Part = Math.Max(0, p.Parts); break;
            case "drop": { p!.Keep(); foreach (var y in (x == "picked" ? p.Things.Where(z => z.Picked && z.Role is "row" or "checkbox" && z.Picked) : [x.Length > 0 ? named(x)! : t!]).ToList()) { Log.Add($"deleted {y.Name}"); p.Things.Remove(y); if (Focus == y) Focus = null; } break; }
            // The list is sorted anew: what was clicked goes to its end. The rows keep their place and only show something else, as many pages do it.
            case "sink": { p!.Keep(); var l = p.Things.Where(y => y.Role == t!.Role && y.In == t.In && y.Part == t.Part).ToList(); int i = l.IndexOf(t!); var was = t!.Copy(); void put(Thing a, Thing b) => (a.Name, a.Value, a.Do, a.Picked) = (b.Name, b.Value, b.Do, b.Picked); for (; i < l.Count - 1; i++) put(l[i], l[i + 1].Copy()); put(l[^1], was); break; }
            case "test": { var m = Regex.Match(x, "^(.+?) /(.+)/ (.+?) else (.+)$"); One(Regex.IsMatch(named(m.Groups[1].Value)?.Value ?? "", m.Groups[2].Value) ? m.Groups[3].Value : m.Groups[4].Value, t); break; }
            case "once": if (onces.Add(p!.Id + x)) Do(x, t); break;
            case "take": p!.Keep(); foreach (var y in p.Things.Where(z => z.Role == "checkbox" && z.Value == "1").ToList()) { Log.Add("archived " + y.Name); p.Things.Remove(y); } break;
            case "enter": { var y = named(x)!; Enter(y); break; } case "send": Send(p!); break; case "busy": if (int.TryParse(x, out var b)) { p!.Busy = b; if (b == 0) Answers(p); } break; case "close": Close(f!); break; case "address": Web(t!.Value, true); break; case "reload": Log.Add("reloaded " + p!.Id); if (p["reload"] is { } r) Do(r, t); break; case "part": p!.Part = int.Parse(x); break; case "top": Panes.Remove(f!); Panes.Insert(0, f!); break; case "size": Place(f!, x); break;
            case "~tab": f!.Act = int.Parse(x); Rest(); break; case "~shut": Shut(f!, int.Parse(x)); break; case "~new": f!.Tabs.Add((Make("new.tab", f.App), new(), new())); f.Act = f.Tabs.Count - 1; Focus = Shown().First(y => y.Name.StartsWith("Address")); Focus.Value = ""; break; case "~min": f!.Small = true; Log.Add($"minimized {f.App.Key} {f.P.Id}"); Rest(); break; case "~max": break; case "~key": Search(); break; case "~app": Run(Apps.First(y => y.Key == x)); break;
            default: throw new FormatException("no such act: " + a);
        }
    }
    void Pick(Page p, Thing t) { foreach (var y in p.Things.Where(y => y.Role == t.Role && y.In == t.In)) y.Picked = y == t; if (p["deck"] != null && t.Role == "row") p.Part = p.Things.Where(y => y.Role == "row").ToList().IndexOf(t) + 1; }
    /// A page is found by its address. {q}: what stands where the pattern has its star.
    public static string? Find(string url) {
        static string bare(string u) => Uri.UnescapeDataString(Regex.Replace(u.Split('#')[0], @"^(https?://)?(www\.)?|/$", "").Replace('+', ' ')); static string plain(string u) => bare(u).ToLowerInvariant(); var q = plain(url); string? best = null; int far = -1;
        foreach (var (id, l) in pages) { var h = l[0].Split('|')[1].Trim(); if (!h.Contains("://")) continue; var k = plain(h); int s = k.IndexOf('*'); if (s < 0 ? q == k || q.Split('?')[0] == k : q.StartsWith(k[..s])) if ((s < 0 ? k.Length + 500 : s) > far) { far = s < 0 ? k.Length + 500 : s; best = id + (s < 0 ? "" : "?" + bare(url)[s..].Split('&')[0]); } }
        return best;
    }
    /// An address, or words for the search. bar: typed into the address bar, so it stays in this tab.
    public void Web(string u, bool bar) {
        u = Regex.Replace(u, @"looplane\.(com|in|shop)", "looplane.example"); bool link = Regex.IsMatch(u.Trim(), @"^(https?://\S+|[\w-]+(\.[\w-]+)+(/\S*)?|localhost(:\d+)?\S*)$"); var url = link ? u.Trim() : "https://www.google.com/search?q=" + Uri.EscapeDataString(u); Log.Add($"went to {url}"); var id = Find(url);
        var f = bar ? Front : Panes.FirstOrDefault(p => p.App.Web && !p.Small) ?? Panes.FirstOrDefault(p => p.App.Web); if (f == null) Panes.Insert(0, f = new() { N = Panes.Count == 0 ? 1 : Panes.Max(p => p.N) + 1, App = Apps.First(a => a.Web), Fresh = true }); else { f.Small = false; Panes.Remove(f); Panes.Insert(0, f); }
        Page g; if (id != null) g = Make(id, f.App); else { g = Make("web.other", f.App); g.Url = url.Contains("://") ? url : "https://" + url; g.Title = new Uri(g.Url).Host; } if (bar && f.Tabs.Count > 0) { var (now, back, on) = f.Tabs[f.Act]; back.Push(now); on.Clear(); f.Tabs[f.Act] = (g, back, on); } else { f.Tabs.Add((g, new(), new())); f.Act = f.Tabs.Count - 1; } Rest();
    }
    void Go(string to) { var f = Front!; var g = Make(to.Contains('?') || P!.Q.Length == 0 ? to : to + "?" + P.Q, f.App); var (now, back, on) = f.Tabs[f.Act]; back.Push(now); on.Clear(); f.Tabs[f.Act] = (g, back, on); Rest(); }
    public Pane Add(App a, string page) { var p = new Pane { N = Panes.Count == 0 ? 1 : Panes.Max(x => x.N) + 1, App = a, Fresh = true }; p.Tabs.Add((Make(page, a), new(), new())); Panes.Insert(0, p); Log.Add($"opened {a.Key} {page}"); Rest(); return p; }
    /// Opens an app, or brings its window back.
    public string? Run(App a) { if (Panes.FirstOrDefault(p => p.App == a) is { } p) Show(p); else Add(a, a.Home); return null; }
    /// A page of Settings by its address. One that isn't in the data opens the first page, as Windows does.
    public void Settings(string uri) { Run(Apps.First(a => a.Key == "settings")); if (pages.FirstOrDefault(g => g.Value.Any(l => l.StartsWith(": uri ") && l[6..].Split(' ').Contains(uri["ms-settings:".Length..]))).Key is { } id) One("go " + id, null); }
    public void Show(Pane p) { p.Small = false; Panes.Remove(p); Panes.Insert(0, p); Log.Add($"showed {p.App.Key} {p.P.Id}"); Rest(); }
    public bool Close(Pane p) { if (p.P.Hung > 0) { Log.Add($"tried to close {p.App.Key}"); return false; } if (p.P["unsaved"] is { } u && Vars.GetValueOrDefault("saved " + p.P.Id) == null && p.P.Things.Any(t => t.Name == u && t.Hidden)) { Panes.Remove(p); Panes.Insert(0, p); One("show " + u, null); return false; } if (p.App.Web) Gone.Add(p.P.Id + (p.P.Q.Length > 0 ? "?" + p.P.Q : "")); Panes.Remove(p); Log.Add($"closed window {p.App.Key} {string.Join(", ", p.Tabs.Select(t => t.now.Id))}"); Rest(); return true; }
    void Shut(Pane f, int i) { var g = f.Tabs[i].now; if (f.Tabs.Count == 1) { Close(f); return; } Gone.Add(g.Id + (g.Q.Length > 0 ? "?" + g.Q : "")); f.Tabs.RemoveAt(i); if (f.Act >= f.Tabs.Count || f.Act > i) f.Act = Math.Max(0, f.Act - 1); Log.Add($"closed tab {g.Id}"); Rest(); }
    void Search() { if (Front?.App.Key == "search") { Panes.RemoveAt(0); Rest(); return; } Add(new("search", "Search", "searchhost", "start"), "start"); Log.RemoveAt(Log.Count - 1); Focus = P!.Things.First(t => t.Text); }
    /// Turns to a slide.
    void Turn(Page p, int i) { var r = p.Things.Where(t => t.Role == "row").ToList(); i = Math.Clamp(i, 1, Math.Max(r.Count, p.Parts)); p.Part = i; if (i <= r.Count) foreach (var t in r) t.Picked = t == r[i - 1]; }
    /// The other assistant has written its answer.
    string asked = ""; public void Answers(Page p) { p.Busy = 0; p.Things.Add(new() { Id = $"{p.Id}#n{count++}", Name = p.Has.FirstOrDefault(h => h.Key.StartsWith("reply ") && asked.Contains(h.Key[6..], StringComparison.OrdinalIgnoreCase)).Value ?? p["reply"] ?? "OK." }); Log.Add($"{p.Id} answered"); if (p["replied"] is { } r) foreach (var a in r.Split(';', StringSplitOptions.TrimEntries)) if (a.StartsWith("file ")) { var x = a[5..].Split(','); Files.Insert(0, new(x[0].Trim(), x[1].Trim(), "just now", "1.2 MB")); } }
    public Thing? Box => Focus is { Role: "text box" } f && P?.Things.Contains(f) == true ? f : P?.Things.LastOrDefault(t => t.Role == "text box" && Open(P, t));
    void Send(Page p) {
        var d = Box; var v = d?.Value ?? ""; var files = p.Things.Where(t => t.Name.StartsWith("Attached: ")).ToList(); if (v.Length == 0 && files.Count == 0) { Log.Add("sent nothing"); return; } var to = p.Things.FirstOrDefault(t => t.Name == "To" && t.Text)?.Value is { Length: > 0 } x ? x : d is { In: { Length: > 0 } g } && g.StartsWith("Thread") ? g : p["to"] ?? "?"; Log.Add($"sent {to}: {v}" + string.Concat(files.Select(t => " +" + t.Name[10..])));
        d!.Value = ""; foreach (var t in files) p.Things.Remove(t); if (p["sent"] is { } s) { Do(s); return; } p.Things.Insert(p.Things.IndexOf(d), new() { Id = $"{p.Id}#n{count++}", Name = "You: " + (v.Length > 0 ? v : "(file)") }); (talks.TryGetValue(p.Id, out var said) ? said : talks[p.Id] = []).Add(v.Length > 0 ? v : "(file)"); asked = v; if (p["reply"] != null) p.Busy = int.TryParse(p["takes"], out var n) ? n : 2;
    }
    /// Return in a field: its own act, or it sends when the page is a chat.
    public void Enter(Thing t) { if (t.Name.StartsWith("Address and search")) Web(t.Value, true); else if (Front?.App.Key == "search") { var v = t.Value; Panes.RemoveAt(0); if (pages.FirstOrDefault(g => g.Value.Any(l => l.StartsWith(": search ") && l[9..].Split('|').Any(x => Text.Clean(v).Contains(Text.Clean(x))))).Key is { } set) { Run(Apps.First(x => x.Key == "settings")); One("go " + set, null); } else if (AppNames.Find(v, Start) is { } a) Run(Apps.First(x => x.Key == a.Target)); else { Log.Add("found nothing for " + v); Rest(); } } else if (t.Do.StartsWith("live ")) { } else if (t.Do.Length > 0) Do(t.Do, t); else if (t.Role == "text box" && P!["to"] != null && P["lines"] == null) Send(P); else if (t.Role == "text box") Write("\n"); }
    public void Write(string s) { if (Focus is not { } t) return; P?.Keep(); int from = marked; marked = -1; t.Value = All ? s : from >= 0 && from <= t.Value.Length ? t.Value[..from] + s : Marked.Length > 0 && t.Value.Contains(Marked) ? t.Value.Replace(Marked, s) : Top ? s + t.Value : t.Value + s; All = false; Marked = ""; if (t.Do.StartsWith("live ")) { Do(t.Do[5..], t); Focus = P?.Things.FirstOrDefault(x => x.Role == t.Role && x.Name == t.Name) ?? t; Top = false; return; } if (P is { } p && p["shell"] == null) Vars.Remove("saved " + p.Id); }
    /// Late: another chat opens a moment after the click. The app waits for that, see Hands.Turns, but not for ever: with VeryLate it opens only once somebody looks again, so what is typed at once would land in the one before.
    public bool Late, VeryLate; string? coming; public void Turns() { if (!VeryLate && coming is { } c) { coming = null; Do(c); } }
    /// What stands where, for OpenChat.
    public List<OpenChat.Bit> Bits => [.. Shown().Where(t => t.Name.Length > 0).Select(t => new OpenChat.Bit(t.Words ? "" : t.Role, t.Name, t.X, t.Y, t.X - (t.Role == "text box" ? 28 : 9)))];
    public string? Click(Thing t, bool twice) {
        Front!.Fresh = false; if (t.Text) { Focus = t; All = Top = false; marked = -1; return null; } bool files = Front.App.Key == "explorer" && t.Role == "row"; if (files && !twice) { Pick(P!, t); return null; }
        if (Late && t.Role == "row" && P?["to"] != null) { coming = t.Do; return null; } if (t.Do.Length > 0) { Do(t.Do, t); return null; } switch (t.Role) { case "checkbox": One("flip", t); break; case "row" or "tab" or "option": Pick(P!, t); if (files) { Log.Add("opened file " + t.Name); if (Files.FirstOrDefault(d => d.Name == t.Name) is { } o) Unfold(o); } break; default: if (t.Picked) { t.Picked = false; Log.Add("pressed again " + t.Name); } else { t.Picked = true; Log.Add("pressed " + t.Name); } break; } return null;
    }
    /// Shows a file in the program for its kind.
    public void Unfold(Doc d) { var (k, g) = d.Name.Split('.')[^1] switch { "pdf" => ("chrome", "doc.pdf"), "docx" => ("word", "word.other"), "xlsx" => ("excel", "excel.other"), "png" or "jpg" => ("photos", "photo.view"), "mp4" => ("player", "player.view"), "txt" => ("notepad", "note.other"), _ => ("explorer", "ex.folder") }; if (d.Page.Length > 0) (k, g) = (Of(d.Page, true).Key, d.Page); Add(Apps.First(x => x.Key == k), g + "?" + d.Name); Log.RemoveAt(Log.Count - 1); }
    public void Attach(string f) { P!.Keep(); int i = Box is { } b ? P.Things.IndexOf(b) : P.Things.Count; P.Things.Insert(i, new() { Id = $"{P.Id}#n{count++}", Name = "Attached: " + f }); Log.Add($"attached {f} on {P.Id}"); if (P["attached"] is { } a) Do(a); }
    /// A file has another name or place now, and an open folder shows that. to: null when it is gone from there.
    public void Moved(string name, string? to) { foreach (var g in Panes.Where(p => p.App.Key == "explorer").SelectMany(p => p.Tabs).Select(t => t.now)) foreach (var r in g.Things.Where(t => t.Role == "row" && t.Name == name).ToList()) if (to == null) g.Things.Remove(r); else r.Name = to; }
    public void Scroll(string d, double pages) { if (P is not { } p) return; int n = Math.Max(1, (int)Math.Round(pages)); if (d is "down" or "up") { if (p["deck"] != null) return; p.Part = Math.Clamp(p.Part + (d == "down" ? n : -n), 0, Math.Max(0, p.Parts)); } Log.Add($"scrolled {d}"); }
    /// A key or shortcut, the way most programs understand it. A page can have its own.
    public void Press(Combo c) {
        var k = (c.Ctrl ? "ctrl+" : "") + (c.Alt ? "alt+" : "") + (c.Shift ? "shift+" : "") + (c.Win ? "win+" : "") + c.Key; var f = Front; var p = P; bool text = Focus?.Text == true; if (k == "win+win") k = "win";
        if (p?["key " + k] is { } own && !(text && k.Length == 1)) { Do(own, Focus); return; } if (text && k.Length == 1) { Write(k); return; }
        switch (k) {
            case "return" when p?.Things.LastOrDefault(t => t.Role is "pop" && !t.Hidden) is { } g && Focus?.In != g.Name: Click(p.Things.First(t => t.In == g.Name && t.Role == "button"), false); break; case "return" or "ctrl+return": if (text) Enter(Focus!); else if (p?.Things.FirstOrDefault(t => t.Role == "row" && t.Picked) is { } r) Click(r, true); break; case "shift+return": Write("\n"); break;
            case "escape": if (f?.App.Key is "search" or "quick") { Panes.RemoveAt(0); Rest(); } else if (p?.Things.LastOrDefault(t => t.Role is "pop" or "menu" && !t.Hidden) is { } o) { if (p["noescape"] == null) One("hide " + o.Name, null); } else if (p?["escape"] is { } e) Do(e); break;
            case "ctrl+w" or "ctrl+f4" when f?.App.Web == true: Shut(f, f.Act); break; case "ctrl+w" or "alt+f4" when f != null: Close(f); break; case "ctrl+t" when f?.App.Web == true: One("~new", null); break; case "ctrl+shift+t" when f?.App.Web == true && Gone.Count > 0: { var id = Gone[^1]; Gone.RemoveAt(Gone.Count - 1); One("tab " + id, null); Log.Add("tab is back " + id.Split('?')[0]); break; }
            case "ctrl+l" or "alt+d" or "f6" when f?.App.Web == true: Focus = Shown().First(t => t.Name.StartsWith("Address")); All = true; break; case "alt+left": One("back", null); break; case "alt+right": One("forward", null); break; case "f5" or "ctrl+r": One("reload", null); break; case "ctrl+tab" or "ctrl+pagedown" when f != null: f.Act = (f.Act + 1) % f.Tabs.Count; Rest(); break; case "ctrl+shift+tab" or "ctrl+pageup" when f != null: f.Act = (f.Act + f.Tabs.Count - 1) % f.Tabs.Count; Rest(); break;
            case "ctrl+home" or "home" when text: Top = true; break; case "ctrl+end" or "end" when text: Top = false; All = false; marked = -1; break; case "ctrl+a": if (text) All = true; else if (p != null) foreach (var t in p.Things.Where(t => t.Role == "row")) t.Picked = true; break; case "ctrl+c" or "ctrl+x": { var s = Marked.Length > 0 ? Marked : text && All ? Focus!.Value : ""; ClipFile = s.Length > 0 ? null : Files.FirstOrDefault(d => p?.Things.Any(t => t.Picked && t.Name == d.Name) == true) ?? ClipFile; if (s.Length > 0) Clip = s; Log.Add("copied " + (s.Length > 0 ? s : ClipFile?.Name ?? "nothing")); if (k == "ctrl+x" && text && All) Write(""); break; }
            case "ctrl+v": if (ClipFile != null) Attach(ClipFile.Name); else if (text) Write(Clip); Log.Add("pasted " + (ClipFile?.Name ?? Clip)); break; case "ctrl+z": if (p is { Past.Count: > 0 }) { var was = Focus?.Id; p.Things = p.Past.Pop(); Focus = p.Things.FirstOrDefault(t => t.Id == was); } Log.Add("undid"); break; case "ctrl+s": Vars["saved " + p?.Id] = "yes"; Log.Add("saved " + p?.Id); break;
            case "tab": { var l = p?.Things.Where(t => t.Text && Open(p, t)).ToList() ?? []; if (l.Count > 0) Focus = l[(l.IndexOf(Focus!) + 1) % l.Count]; All = true; break; } case "ctrl+shift+left" when text: { var v = Focus!.Value; int i = marked >= 0 ? marked : v.Length; while (i > 0 && char.IsWhiteSpace(v[i - 1])) i--; while (i > 0 && !char.IsWhiteSpace(v[i - 1])) i--; marked = i; break; } case "shift+home" when text: { p?.Keep(); int i = Focus!.Value.LastIndexOf('\n') + 1; marked = i; break; } case "backspace" or "forwarddelete" or "delete" when text: if (marked >= 0) { Focus!.Value = Focus.Value[..Math.Min(marked, Focus.Value.Length)]; marked = -1; } else if (All) Write(""); else if (Focus!.Value.Length > 0) Focus.Value = Focus.Value[..^1]; break; case "forwarddelete" or "delete": One("drop picked", null); break; case "ctrl+backspace" when text: p!.Keep(); Focus!.Value = Regex.Replace(Focus.Value, @"\S+\s*$", ""); break;
            case "win" or "win+s" or "ctrl+escape": Search(); break; case "win+a": Add(new("quick", "Quick settings", "shellexperiencehost", "quick"), "quick"); Log.RemoveAt(Log.Count - 1); break; case "win+i": Run(Apps.First(a => a.Key == "settings")); break; case "ctrl+j" when f?.App.Web == true: One("tab dl.page", null); break; case "win+d": foreach (var x in Panes) x.Small = true; Log.Add("showed the desktop"); break; case "alt+tab": if (Panes.Where(x => x != f).FirstOrDefault() is { } n) Show(n); break; case "win+left" or "win+right" when f != null: Place(f, k[4..]); Log.Add($"placed {f.App.Key} {k[4..]} half"); break;
            case "down" or "up" or "pagedown" or "pageup" or "right" or "left" or "space" when p is { } d && d["deck"] != null: { int i = d.Part + (k is "down" or "pagedown" or "right" or "space" ? 1 : -1); Turn(d, i); break; } case "pagedown" or "space" or "ctrl+end" or "end": Scroll("down", k.EndsWith("end") ? 99 : 1); break; case "pageup" or "ctrl+home" or "home": Scroll("up", k.EndsWith("home") ? 99 : 1); break;
            case "down" or "up" when p != null: { var l = p.Things.Where(t => t.Role == "row" && Open(p, t)).ToList(); int i = l.FindIndex(t => t.Picked); if (l.Count > 0) Pick(p, l[Math.Clamp(i + (k == "down" ? 1 : -1), 0, l.Count - 1)]); break; } default: Log.Add("key " + k); break;
        }
    }
}
