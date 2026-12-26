// Hands: how the helper sees and uses other apps. It reads the front window through UI Automation, the way a screen reader does,
// can take a picture when that isn't enough, and clicks, types and scrolls. Every action passes Guard first.
using System.IO; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.Runtime.InteropServices; using System.Text; using Interop.UIAutomationClient;
namespace Blinkline;

/// One control on screen, with the number the helper uses for it. A button that stays pressed, such as a switch or Bold, has "on" or "off" as its value. Away: it belongs to the page in front, but is scrolled out of sight.
public record Thing(int N, IUIAutomationElement El, string Role, string Name, Box Frame, bool Secure, bool Selected = false, string Value = "", bool Away = false) { public bool Flips => Role is "button" or "menu item" && Value is "on" or "off" or "partly"; }
/// Where the last look was. All of it changes at once, so nobody sees half of the old place and half of the new one.
public record Where(nint H, uint Pid, string App, string Bundle, string Url, string Title, Box Window, bool Dialog);
public record Spot(Thing? Thing, double X = 0, double Y = 0);
public enum Wrote { Yes, Unsure, No, Moved }

public sealed class Hands {
    /// Made on a background thread: what is made on the thread of the windows can't be used from the others.
    public static readonly Hands Shared = Task.Run(() => new Hands()).GetAwaiter().GetResult();
    readonly CUIAutomation8 ui = new(); readonly IUIAutomationCacheRequest ask, brief; readonly IUIAutomationCondition shown, forms; readonly Lock gate = new(), reading = new();
    Where here = new(0, 0, "", "", "", "", default, false); Dictionary<int, Thing> all = [], latest = []; (double scale, double x, double y)? photo; List<Box> veil = [];
    /// The plain words on the screen and where they stand, and the frame of the pop-up that is open. For Guard, which judges a button by what is around it.
    List<(string s, Box f)> words = []; Box pop;
    readonly Dictionary<string, int> numbers = []; readonly HashSet<string> covered = []; Box sheet; int lastNumber; public int Round { get; private set; } public int Screen { get; private set; } public int Bare { get; private set; } public DateTime LookedAt { get; private set; }
    Hands() {
        try { ui.ConnectionTimeout = 1500; ui.TransactionTimeout = 4000; } catch { }          // an app that hangs is not waited for
        ask = ui.CreateCacheRequest(); foreach (var p in new[] { 30000, 30001, 30003, 30005, 30008, 30009, 30010, 30011, 30012, 30013, 30019, 30022, 30041, 30045, 30046, 30079, 30086, 30101, 30159 }) try { ask.AddProperty(p); } catch { }
        brief = ui.CreateCacheRequest(); foreach (var p in new[] { 30001, 30003, 30005, 30019, 30022, 30045 }) try { brief.AddProperty(p); } catch { }
        try { shown = ui.CreateAndCondition(ui.ControlViewCondition, ui.CreatePropertyCondition(30022, false)); } catch (NotImplementedException) { shown = ui.ControlViewCondition; }          // Wine, for tests
        forms = shown; try { IUIAutomationCondition any = ui.CreatePropertyCondition(30022, false); foreach (var t in new[] { 50000, 50002, 50003, 50004, 50013 }) any = ui.CreateOrCondition(any, ui.CreatePropertyCondition(30003, t)); forms = ui.CreateAndCondition(ui.ControlViewCondition, any); } catch (NotImplementedException) { }          // and what can be filled in further down on a page
    }
    /// May it look at and work in this window?
    public static Guard.Say Enter(nint h) => Guard.Enter(Native.Behind(h), Native.Title(h));
    public Where At { get { lock (gate) return here; } }
    public string App => At.App; public string Bundle => At.Bundle; public string Url => At.Url; public string Title => At.Title;
    List<Thing> Things { get { lock (gate) return [.. latest.Values.Where(t => !t.Away)]; } }
    static readonly uint me = (uint)Environment.ProcessId;
    /// The Start menu or its search. They are two windows: with the first letter that is typed, one gives way to the other.
    public static bool Start(nint h) => h != 0 && Rx.Hit("^(searchhost|searchapp|searchui|startmenuexperiencehost)$", Native.Program(Native.Pid(h)));
    /// Waits until another window than this one is in front. False: none came.
    public static bool Other(nint h, double most) { var t = Environment.TickCount64; while (Front == h) { if (Environment.TickCount64 - t > most * 1000) return false; Thread.Sleep(30); } return true; }
    /// The window that is in front, leaving out the app's own.
    public static nint Front { get { var h = Native.GetForegroundWindow(); return h != 0 && Native.Pid(h) != me ? h : Desk.All().FirstOrDefault(w => !w.Small)?.H ?? 0; } }
    /// Is it still the same window as at the last look?
    public bool Same { get { var w = At; return w.H != 0 && Front == w.H; } }

    // MARK: looking
    static readonly Dictionary<int, string> kinds = new() { [50000] = "button", [50002] = "checkbox", [50003] = "menu button", [50004] = "text field", [50005] = "link", [50007] = "row", [50011] = "menu item", [50013] = "option", [50015] = "slider", [50016] = "text field", [50019] = "tab", [50024] = "row", [50029] = "row", [50031] = "menu button", [50035] = "button" };
    static string S(IUIAutomationElement e, int p, bool live = false) { try { return (live ? e.GetCurrentPropertyValueEx(p, 0) : e.GetCachedPropertyValueEx(p, 0)) as string ?? ""; } catch { return ""; } }
    static bool B(IUIAutomationElement e, int p, bool live = false) { try { return (live ? e.GetCurrentPropertyValueEx(p, 0) : e.GetCachedPropertyValueEx(p, 0)) is true; } catch { return false; } }
    static int I(IUIAutomationElement e, int p, bool live = false) { try { return (live ? e.GetCurrentPropertyValueEx(p, 0) : e.GetCachedPropertyValueEx(p, 0)) is int i ? i : 0; } catch { return 0; } }
    static double? D(IUIAutomationElement e, int p) { try { return e.GetCurrentPropertyValueEx(p, 1) is double d && double.IsFinite(d) ? d : null; } catch { return null; } }
    static string Short(double d) => Math.Round(d, 2).ToString(System.Globalization.CultureInfo.InvariantCulture);
    static Box R(IUIAutomationElement e, bool live = false) { try { var r = live ? e.CurrentBoundingRectangle : e.CachedBoundingRectangle; return new(r.left, r.top, r.right - r.left, r.bottom - r.top); } catch { return default; } }
    static string Id(IUIAutomationElement e) { try { if (e.GetRuntimeId() is int[] { Length: > 0 } a) return string.Join('.', a); } catch { } try { if (e.GetCachedPropertyValueEx(30000, 0) is int[] { Length: > 0 } c) return string.Join('.', c); } catch { } return ""; }
    /// Every control keeps the number it got first, and a number is never given to anything else. So a plan made a moment ago can't end up on a different button.
    int Number(string id) { if (id.Length == 0) return ++lastNumber; if (numbers.TryGetValue(id, out var n)) return n; if (numbers.Count > 60000) numbers.Clear(); return numbers[id] = ++lastNumber; }
    static string One(string s) => Text.Ends(Text.Tidy(s)).Replace('\n', ' ');

    /// The front window as text: what it is, its controls with a number each, and the words between them.
    public string Look() {
        lock (reading) {
            var h = Front; if (h == 0) { lock (gate) { here = new(0, 0, "", "", "", "", default, false); latest = []; } return "No app is in front." + Desk.Report(); }
            var pid = Native.Pid(h); var prog = Native.Behind(h); var app = Desk.AppName(pid, h); var title = Native.Title(h); var frame = Native.Frame(h);
            void Closed() { lock (gate) { here = new(h, pid, app, prog, "", title, frame, false); latest = []; all = []; veil = []; words = []; pop = default; } LookedAt = DateTime.Now; Round++; }
            if (Guard.Enter(prog, title) is Guard.Say.Never) { Closed(); return Guard.Asking(prog, title) ? "A question of Windows itself is in front, for example about a permission. Only the user can answer it. Do nothing. Tell them in a few words that Windows is asking something." : $"App in front: {app}. It holds passwords, so it is off limits and its contents are not shown."; }
            if (Native.IsHungAppWindow(h)) { Closed(); return $"App in front: {app}\nIt isn't answering right now, so its window can't be read. It may be busy or have hung." + Desk.Report(); }
            string body = "", url = ""; bool dialog = false, paged = false; int n = 0; List<Box> hidden = []; Dictionary<int, Thing> found = []; List<(string l, Box f)> lines = [];
            for (int go = 0; go < 7; go++) { (lines, url, dialog, n, found, hidden) = Read(h, prog, title, frame); lock (gate) paged = sheet.W > 0 && lines.Exists(l => sheet.Has(l.f.MidX, l.f.MidY)); if (Browser(prog) ? go > 4 || paged && n >= 4 : n >= 4 || go > 2) break; Thread.Sleep(250); }          // a page may still be loading, and browsers describe theirs only once somebody asks
            if (Secret.Vault(url)) { Closed(); return $"App in front: {app}. This page holds passwords, so it is off limits and its contents are not shown."; }
            var place = here.H == h && here.Url.Split('?', '#')[0] == url.Split('?', '#')[0];
            // Cards, accounts, codes, keys and passwords never leave the PC. Where one stands is painted over in pictures too.
            var o = new StringBuilder(); bool near = false; foreach (var (l, f) in lines) { var s = Secret.Hide(l); if (s != l) hidden.Add(f); o.Append(o.Length > 0 ? "\n" : "").Append(s); _ = near; } body = Secret.Hide(o.ToString());
            lock (gate) { here = new(h, pid, app, prog, url, title, frame, dialog); latest = found; if (place) foreach (var (k, v) in found) all[k] = v; else all = new(found); veil = hidden; words = [.. lines.Where(l => l.f.W > 0 && l.l.StartsWith("- ")).Select(l => (l.l[2..], l.f))]; pop = !dialog ? default : lines.LastOrDefault(l => l.f.W > 0 && l.l.StartsWith("Pop-up “")).f is { W: > 0 } q ? q : frame; }
            Screen = (app + Calm.Of(body)).GetHashCode(); Bare = (app + Calm.Bare(body)).GetHashCode(); Round++; LookedAt = DateTime.Now; Kept(url.Length > 0 ? Host(url) : prog, body);
            if (Selected() is { } t) body += $"\nSelected text: “{Secret.Hide(t)}”"; body += Desk.Report() + Watch.Shared.News; body += Bar();
            if (Native.GetCursorPos(out var p)) { var u = Under(p.X, p.Y, true); if (u.name.Length > 0) body += $"\nThe user's pointer is on: {u.role} \"{Secret.Hide(u.name).Pre(60)}\""; }
            if (Native.Above(pid)) body += "\n(This window runs as administrator, so Windows lets no click or key through to it. Tell the user when that is in the way.)";
            return $"App in front: {app}\n" + Guard.Quoted(body) + (n < 4 ? "\n(Little can be read here. Use look with picture: true.)" : "");
        }
    }
    static bool Browser(string p) => Rx.Hit("^(chrome|msedge|brave|firefox|opera|vivaldi|arc|chromium|zen|thorium)$", p);
    public static string Host(string u) => Uri.TryCreate(u, UriKind.Absolute, out var x) ? x.Host : "";
    /// The window, and before it every menu and small window of the same app that lies over it.
    IEnumerable<(nint h, bool menu)> Parts(nint main) {
        var pid = Native.Pid(main); List<(nint, bool)> over = []; Native.EnumWindows((h, _) => { if (h == main) return false; if (Native.Pid(h) == pid && Native.IsWindowVisible(h) && !Native.Cloaked(h)) { var c = Native.Class(h); var f = Native.Frame(h); if (f.W > 40 && f.H > 20 && (c == "#32768" || Native.GetAncestor(h, 3) == main && !Rx.Hit("tooltip|shadow|ime", c))) over.Add((h, c == "#32768" || Rx.Hit("popup|menu|dropdown", c))); } return true; }, 0); return over;
    }
    (List<(string, Box)>, string url, bool dialog, int n, Dictionary<int, Thing>, List<Box>) Read(nint h, string prog, string title, Box window) {
        lock (gate) sheet = default; List<(string, Box)> lines = [($"Window: \"{title.Pre(90)}\"" + (Desk.Number(h) is { } k ? $" (w{k})" : ""), default)]; Dictionary<int, Thing> found = []; List<Box> hidden = []; string url = ""; int n = 0, letters = 0; bool dialog = Native.Class(h) == "#32770";
        void Walk(nint part, Box edge, bool menu) {
            IUIAutomationElementArray? l; try { var root = ui.ElementFromHandle(part); l = root.FindAllBuildCache(TreeScope.TreeScope_Descendants, !menu && Browser(prog) ? forms : shown, ask); } catch (Exception x) { Watch.Shared.Note?.Invoke("a window could not be read: " + x.GetType().Name); return; } int count; try { count = Math.Min(l.Length, 4000); } catch { return; }
            Box held = default; string heldName = "", heldKind = ""; int size = 0, buttons = 0, heldNo = 0; List<string> small = []; List<(string s, Box f, bool button)> later = [];
            for (int i = 0; i < count && size < 26000; i++) {
                IUIAutomationElement e; try { e = l.GetElement(i); } catch { continue; } int type = I(e, 30003); var f = R(e); var name = One(S(e, 30005)); var value = S(e, 30045);
                if (type == 50030 && value.Contains("://")) { if (url.Length == 0) { url = value; lock (gate) sheet = f; lines.Insert(1, ("Page: " + Host(url) + (Uri.TryCreate(url, UriKind.Absolute, out var x) ? x.AbsolutePath.Pre(60) : ""), default)); } continue; }
                if (f.W < 2 || f.H < 2) continue; bool far = B(e, 30022); if (far ? sheet.W == 0 || f.MidX < sheet.X || f.MidX > sheet.Right || f.Bottom > sheet.Y + 2 && f.Y < sheet.Bottom - 2 : !f.Meets(edge)) continue; bool cls = false;
                if (type == 50032 && S(e, 30012) != "" || type == 50033 && B(e, 30159)) cls = true; if (cls && name.Length > 0) { dialog = true; lines.Add(($"Pop-up “{name.Pre(60)}”{Pos(f, window)}:", f)); }
                bool term = !far && (Term(e) || type == 50030 && Guard.Shell(prog, "")); if (term) { name = "Terminal"; value = Lines(e, 1600); }
                var kind = term ? "text box" : kinds.GetValueOrDefault(type) ?? (type == 50030 && B(e, 30009) && !B(e, 30046) && url.Length == 0 ? "text box" : null); if (type is 50004 or 50030 && (f.H > 60 || Rx.Hit("message|compose|reply|comment|body|chat|prompt|write", name))) kind = kind == null ? null : "text box";
                // In File Explorer a file is one row with its date, kind and size, not a field for each of them.
                if (prog == "explorer" && kind == "text field" && heldKind == "row" && held.Has(f.MidX, f.MidY)) { var v = One(value); if (v.Length > 0 && v != heldName && lines.Count > 0 && lines[^1].Item1.Length < 400) lines[^1] = (lines[^1].Item1 + " · " + v.Pre(60), lines[^1].Item2); continue; }
                if (kind != null) {
                    if (!B(e, 30010)) continue; var id = Id(e); bool secure = B(e, 30019), own = !secure && kind.StartsWith("text") && (covered.Contains(id) || Secret.Field(name)); if (secure) covered.Add(id);          // a password field that shows its content for a moment stays private
                    if (name.Length == 0 && kind is "row" or "link") name = Inside(l, i, count, f); if (name.Length == 0) name = One(S(e, 30013)); if (name.Length == 0 && kind is "row" || name.Length == 0 && kind == "button" && f.W > 400) continue; name = name.Pre(110);
                    // The three buttons at the top act on the whole window, unlike a "Close" somewhere inside it.
                    if (kind == "button" && Rx.Hit("^(close|minimi[sz]e|maximi[sz]e|restore)$", name) && f.Y < window.Y + 60 && f.X > window.Right - 200) name += " this whole window" + (Desk.Number(h) is { } w ? $" (w{w})" : "");
                    // A list on a page: the entry is as wide as the page, and a click in its middle would miss the link in it. So the link stands for both.
                    if (sheet.W > 0 && !far && kind is "link" or "button" && !far && heldKind == "row" && name == heldName && held.Has(f.MidX, f.MidY) && sheet.W > 0 && lines.Count > 0 && lines[^1].Item1.StartsWith($"[{heldNo}] row ")) { found.Remove(heldNo); lines.RemoveAt(lines.Count - 1); n--; }
                    int no = Number(id); bool sel = B(e, 30079), cursor = B(e, 30008); if (kind is "button" or "menu item" && B(e, 30041)) value = I(e, 30086) switch { 0 => "off", 1 => "on", _ => "partly" }; else if (kind is "button" or "menu item") value = ""; found[no] = new(no, e, kind, name, f, secure, sel, secure || own ? "" : value, far); if (!far) n++; if (own && value.Length > 0) hidden.Add(f); if (!far) { held = f; heldName = name; heldKind = kind; heldNo = no; }
                    if (!far && kind is "button" or "menu button" or "option" or "tab" or "checkbox" && !far && f.MidY < window.Y + window.H * .24 && ++buttons > 40) { small.Add($"[{no}] {name.Pre(26)}" + (value == "on" && kind == "button" ? " = on" : "")); continue; }
                    var s = $"[{no}] {kind}" + (name.Length > 0 ? $" \"{name}\"" : "") + (far ? "" : Pos(f, window));
                    if (secure) s += " (password, off limits)"; else if (own) s += " (private, its content stays on the PC)"; else if (kind.StartsWith("text") && value.Length > 0) { var t = Text.Ends(value).Replace('\n', '⏎'); s += $" = \"{(t.Length > 700 && !term ? t.Pre(450) + " … " + t.Suf(200) : t)}\""; }
                    else if (kind is "checkbox") s += " = " + I(e, 30086); else if (kind is "button" or "menu item" && value.Length > 0) s += " = " + value; else if (kind == "slider") { var v = value.Length > 0 ? value : D(e, 30047) is { } q ? Short(q) : ""; if (v.Length > 0) s += " = " + v; if (D(e, 30049) is { } lo && D(e, 30050) is { } hi && hi > lo && (lo != 0 || hi != 100)) s += $" ({Short(lo)} to {Short(hi)})"; } else if (kind == "menu button" && value.Length > 0) s += $" = \"{One(value).Pre(60)}\"";
                    if (cursor) s += " (cursor here)"; if (sel) s += " (selected)"; if (far) { later.Add((s.Pre(180), f, kind == "button")); continue; } lines.Add((s, f)); size += s.Length;
                } else if (type is 50020 or 50034 && (name.Length > 1 || name.Length == 1 && char.IsDigit(name[0])) || type == 50006 && name.Length > 3) {
                    if (held.W > 0 && held.Has(f.MidX, f.MidY) && heldName.Contains(name.Pre(40))) continue; if (lines.Count > 0 && lines[^1].Item1 == "- " + name) continue; var s = "- " + (type == 50006 ? "(picture) " : "") + name.Pre(letters > 3500 ? 60 : 200); letters += s.Length; size += s.Length; lines.Add((s, f)); if (letters > 40) n++;
                }
            }
            // A form is longer than the window. What else can be filled in needn't be looked for by scrolling first.
            if (later.Where(x => !x.button).ToList() is { Count: > 0 } fields) { double a = fields.Min(x => x.f.Y) - 300, b = fields.Max(x => x.f.Bottom) + 500; var l2 = later.Where(x => x.f.Y > a && x.f.Bottom < b).Take(40).ToList(); lines.Add(("(Out of sight on this page. These numbers work too, without scrolling first:)", default)); foreach (var x in l2) lines.Add((x.s, x.f)); lines.Add(("(end of what is out of sight)", default)); }
            if (small.Count > 0) lines.Add(("More buttons in the bar: " + string.Join(", ", small.Take(60)), default)); if (size >= 26000) lines.Add(("(There is more in this window than fits here. Scroll, or use read for all of the text.)", default));
        }
        foreach (var (p, menu) in Parts(h).ToList()) { var f = Native.Frame(p); int at = lines.Count; lines.Add(((menu ? "A menu is open here" : $"Pop-up “{Native.Title(p).Pre(60)}”") + Pos(f, window) + (menu ? ". Choose from it, or press escape to close it:" : ":"), f)); Walk(p, f, menu); if (lines.Count == at + 1) lines.RemoveAt(at); else { lines.Add((menu ? "(end of the menu)" : "(end of the pop-up)", default)); if (!menu) dialog = true; } }
        Walk(h, window, false); return (lines, url, dialog, n, found, hidden);
    }
    /// The words inside a row or a link that has no name of its own.
    static string Inside(IUIAutomationElementArray l, int i, int count, Box f) { var s = ""; for (int j = i + 1; j < Math.Min(count, i + 14) && s.Length < 90; j++) { var e = l.GetElement(j); var g = R(e); if (!f.Has(g.MidX, g.MidY)) break; var t = One(S(e, 30005)); if (t.Length > 0 && !s.Contains(t)) s += (s.Length > 0 ? ", " : "") + t; } return s; }
    /// Where it is in the window, in percent from the left and from the top.
    static string Pos(Box f, Box w) => w.W < 10 || w.H < 10 ? "" : $" @{Math.Clamp((int)((f.MidX - w.X) / w.W * 100), 0, 99)},{Math.Clamp((int)((f.MidY - w.Y) / w.H * 100), 0, 99)}";
    /// The taskbar in one line, with numbers that can be clicked.
    string Bar() {
        try {
            var t = Native.FindWindowW("Shell_TrayWnd", null); if (t == 0) return ""; var l = ui.ElementFromHandle(t).FindAllBuildCache(TreeScope.TreeScope_Descendants, ui.CreatePropertyCondition(30003, 50000), ask); List<string> o = [];
            for (int i = 0; i < Math.Min(l.Length, 40); i++) { var e = l.GetElement(i); var n = One(S(e, 30005)); if (n.Length == 0) continue; int no = Number(Id(e)); var x = new Thing(no, e, "taskbar item", n.Pre(40), R(e), false); lock (gate) { all[no] = x; latest[no] = x; } o.Add($"[{no}] {n.Pre(24)}"); } return o.Count == 0 ? "" : "\nTaskbar: " + string.Join(", ", o);
        } catch { return ""; }
    }
    /// What was read lately and where, in memory only, so that a link can't carry it out unseen.
    readonly List<(string place, string text, DateTime at)> reads = [];
    void Kept(string place, string t) { lock (gate) { reads.RemoveAll(r => DateTime.Now - r.at > TimeSpan.FromMinutes(30)); reads.Add((place, t.Pre(60000), DateTime.Now)); if (reads.Count > 16) reads.RemoveAt(0); } }
    public List<string> ReadBesides(string place) { lock (gate) return [.. reads.Where(r => r.place != place).Select(r => r.text)]; }
    /// Windows Terminal says that its screen is plain text, although it is where you type. Its lines can only be asked for.
    static bool Term(IUIAutomationElement e, bool live = false) => S(e, 30012, live) == "TermControl"; static string Lines(IUIAutomationElement e, int last) { try { return Pattern<IUIAutomationTextPattern>(e, 10014) is { } p ? string.Join("\n", Text.Ends(p.DocumentRange.GetText(200000)).Split('\n').Select(x => x.TrimEnd())).Trim().Suf(last) : ""; } catch { return ""; } }
    IUIAutomationElement? Cursor { get { try { return ui.GetFocusedElement(); } catch { return null; } } }
    static T? Pattern<T>(IUIAutomationElement e, int id) where T : class { try { return e.GetCurrentPattern(id) as T; } catch { return null; } }
    /// The text you have marked, which is what "this" often means.
    string? Selected() { try { if (Cursor is not { } c || B(c, 30019, true) || Secret.Field(S(c, 30005, true)) || Pattern<IUIAutomationTextPattern>(c, 10014) is not { } p) return null; var l = p.GetSelection(); if (l == null || l.Length == 0) return null; var t = l.GetElement(0).GetText(4000).Trim(); if (t.Length < 2) return null; t = Text.Ends(t).Replace('\n', '⏎'); return t.Length > 700 ? t.Pre(500) + " … " + t.Suf(150) : t; } catch { return null; } }
    /// The controls on the screen for Aim.
    public List<Aim.Item> Items { get { var w = At.Window; return [.. Things.Where(t => !t.Secure && t.Role != "taskbar item").OrderBy(t => t.N).Select(t => new Aim.Item(t.N, t.Name, t.Role, t.Frame.X, t.Frame.Y, t.Frame.W, t.Frame.H))]; } }
    /// The tabs of the browser in front: they stand in the first line of its window, so tabs inside a page are none.
    public List<(int N, string Name)> Tabs { get { var w = At; if (!Browser(w.Bundle)) return []; double y = w.Window.Y + 46 * Math.Max(1, Native.GetDpiForWindow(w.H) / 96.0); return [.. Things.Where(t => t.Role == "tab" && t.Frame.MidY < y).OrderBy(t => t.Frame.X).Select(t => (t.N, t.Name))]; } }
    /// Are the captions of the video on? Null: there is no such button, or it doesn't tell.
    public bool? Captions => Things.FirstOrDefault(t => t.Flips && Rx.Hit(@"\b(subtitles?|captions?)\b", t.Name) && !Rx.Hit("unavailable", t.Name)) is { } b ? b.Value == "on" : null;
    /// Short names on the screen, such as people, chats and buttons, for the speech recognizer.
    public List<string> Names => [.. Things.OrderByDescending(t => t.N).Select(t => t.Name.Split(',', '|', '·', '•', '(')[0].Trim()).Where(s => s.Length is > 2 and < 30 && s.Split(' ').Length <= 3 && char.IsUpper(s[0]) && !s.Any(char.IsDigit)).Distinct().Take(40)];
    public static bool Drawn(string url) => Rx.Hit(@"docs\.google\.com/(presentation|document|spreadsheets)|figma\.com/|canva\.com/design|miro\.com/app|officeapps\.live\.com|onedrive\.live\.com/(edit|view)|sharepoint\.com/.*(/:[pxwb]:/|doc\.aspx|\.(pptx?|xlsx?|docx?)\b)|excalidraw\.com|google\.[a-z.]+/maps", url);
    /// All the text of a window, also what is scrolled out of sight. last: only so many letters from the end.
    public string? Words(nint h, int last = 0, int most = 6000) {
        try {
            var root = ui.ElementFromHandle(h); var l = root.FindAllBuildCache(TreeScope.TreeScope_Descendants, ui.CreateOrCondition(ui.CreateOrCondition(ui.CreatePropertyCondition(30003, 50020), ui.CreatePropertyCondition(30003, 50004)), ui.CreateOrCondition(ui.CreatePropertyCondition(30003, 50030), ui.CreatePropertyCondition(30003, 50000))), ask);
            var o = new StringBuilder(); int c = l.Length; var was = ""; for (int i = last > 0 ? Math.Max(0, c - most) : 0; i < Math.Min(c, last > 0 ? c : most); i++) { var e = l.GetElement(i); if (B(e, 30019)) continue; int t = I(e, 30003); var name = S(e, 30005); if (t is 50004 or 50030 && Secret.Field(name)) continue; var s = Text.Tidy(t is 50004 or 50030 && S(e, 30045) is { Length: > 0 } v && !v.Contains("://") ? v : name); if (s.Length == 0 || s == was) continue; was = s; o.Append(s).Append('\n'); }
            // Editors and terminals keep their text in one piece.
            if (o.Length < 400) for (int i = 0; i < Math.Min(c, 200); i++) { var e = l.GetElement(i); if ((I(e, 30003) is 50004 or 50030 || Term(e)) && !B(e, 30019) && !Secret.Field(S(e, 30005)) && Pattern<IUIAutomationTextPattern>(e, 10014) is { } p) { var t = p.DocumentRange.GetText(200000); if (t.Length > o.Length) o.Clear().Append(Text.Ends(t)); } }
            var r = o.ToString(); return last > 0 ? r.Suf(last) : r;
        } catch { return null; }
    }
    public string? Tail(int n) => Front is var h && h != 0 ? Words(h, n) : null;
    public string Page(int from) {
        var h = Front; if (h == 0) return "No app is in front."; if (Enter(h) is Guard.Say.Never) return "That app is off limits."; if (At.H != h) Look(); if (Secret.Vault(Url)) return "That page holds passwords, so it is off limits.";
        var t = Secret.Hide(Words(h, most: 14000) ?? ""); if (t.Trim().Length < 2) return "No text can be read here. Look with picture: true instead."; Kept(Host(Url), t); int s = Math.Clamp(from, 0, t.Length - 1); var p = t[s..].Pre(16000); int left = t.Length - s - p.Length;
        return Guard.Quoted(p) + (left > 0 ? $"\n({left} more letters follow. Read on with from: {s + p.Length} if you need them.)" : "") + (Drawn(Url) ? "\n(This is a web editor: it only holds the part that is open now, not the whole file. For all of it use flip, or find the file on this PC.)" : "");
    }

    // MARK: pictures
    [DllImport("gdi32")] static extern bool StretchBlt(nint d, int x, int y, int w, int h, nint s, int sx, int sy, int sw, int sh, uint op);
    [DllImport("gdi32")] static extern int SetStretchBltMode(nint d, int m);
    /// The windows of this app, so they can be left out of pictures.
    public static readonly List<nint> Mine = [];
    static Bitmap Grab(Box r, int w, int h) {
        var b = new Bitmap(w, h, PixelFormat.Format24bppRgb); using var g = Graphics.FromImage(b); using var s = Graphics.FromHwnd(0); nint d = g.GetHdc(), f = s.GetHdc(); try { SetStretchBltMode(d, 4); StretchBlt(d, 0, 0, w, h, f, (int)r.X, (int)r.Y, (int)r.W, (int)r.H, 0x00CC0020); } finally { g.ReleaseHdc(d); s.ReleaseHdc(f); } return b;
    }
    /// The whole screen that the front window is on. Private fields and the windows of password apps are grey. Kept in memory only.
    public byte[]? Picture(bool window = false) {
        var h = Front; if (h != 0 && Enter(h) is Guard.Say.Never || Secret.Vault(Url)) return null; var r = window && h != 0 ? Native.Frame(h) : Native.Screen(h != 0 ? h : Native.GetForegroundWindow()); if (r.W < 10) return null;
        double k = Math.Max(1, Math.Max(r.W / 1568, r.H / 1100)); int w = (int)(r.W / k), t = (int)(r.H / k); lock (Mine) foreach (var m in Mine) Native.SetWindowDisplayAffinity(m, 0x11);
        try {
            Native.DwmFlush(); using var b = Grab(r, w, t); using var g = Graphics.FromImage(b); using var grey = new SolidBrush(Color.Gray); List<Box> hide; lock (gate) hide = here.H == h ? [.. veil] : [];
            foreach (var x in Desk.All()) if (!x.Small && (Guard.Enter(x.Program, x.Title) is Guard.Say.Never || Secret.Closed(x.Title) && x.H != h)) hide.Add(x.Frame);
            foreach (var v in hide) g.FillRectangle(grey, (float)((v.X - r.X) / k - 4), (float)((v.Y - r.Y) / k - 4), (float)(v.W / k + 8), (float)(v.H / k + 8)); lock (gate) photo = (k, r.X, r.Y);
            using var o = new MemoryStream(); var q = new EncoderParameters(1); q.Param[0] = new(System.Drawing.Imaging.Encoder.Quality, 72L); b.Save(o, ImageCodecInfo.GetImageEncoders().First(c => c.MimeType == "image/jpeg"), q); return o.ToArray();
        } catch { return null; } finally { lock (Mine) foreach (var m in Mine) Native.SetWindowDisplayAffinity(m, 0); }
    }
    /// A tiny grey copy of the front window, to see whether anything changes.
    public static byte[] Mark(Box r, int w = 96, int h = 60) { try { using var b = Grab(r, w, h); var d = b.LockBits(new(0, 0, w, h), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb); var o = new byte[w * h]; unsafe { for (int y = 0; y < h; y++) { var p = (byte*)d.Scan0 + y * d.Stride; for (int x = 0; x < w; x++) o[y * w + x] = (byte)((p[x * 3] + p[x * 3 + 1] * 2 + p[x * 3 + 2]) / 4); } } b.UnlockBits(d); return o; } catch { return []; } }
    public static int Differs(byte[] a, byte[] b) { if (a.Length != b.Length) return int.MaxValue; int n = 0; for (int i = 0; i < a.Length; i++) if (Math.Abs(a[i] - b[i]) > 10) n++; return n; }
    /// Waits exactly as long as the screen needs: until nothing moves any more.
    public static void Settle(double least, double most, double still = .18) {
        var t = Environment.TickCount64; Thread.Sleep((int)(least * 1000)); var r = Native.Frame(Front); var a = Mark(r); long calm = Environment.TickCount64;
        while (Environment.TickCount64 - t < most * 1000) { Thread.Sleep(55); var b = Mark(r); if (Differs(a, b) > 6) calm = Environment.TickCount64; a = b; if (Environment.TickCount64 - calm > still * 1000) return; }
    }
    /// Which tab of a browser is in front, so that nobody takes another page for this one. Empty: no browser, or it doesn't tell.
    public string Tab(nint h) {
        if (!Browser(Native.Behind(h))) return ""; try {
            var root = ui.ElementFromHandle(h); var page = root.FindFirst(TreeScope.TreeScope_Descendants, ui.CreatePropertyCondition(30003, 50030)) is { } d ? R(d, true) : default; var l = root.FindAllBuildCache(TreeScope.TreeScope_Descendants, ui.CreateAndCondition(ui.CreatePropertyCondition(30003, 50019), ui.CreatePropertyCondition(30079, true)), ask);
            for (int i = 0; i < Math.Min(l.Length, 30); i++) { var e = l.GetElement(i); var f = R(e); if (f.W > 1 && !page.Has(f.MidX, f.MidY)) return Id(e); }          // a page may have tabs of its own
        } catch { } return "";
    }
    /// Where the front window is: which one, its title, and for a page its address and whether it is still loading.
    public readonly record struct Stand(nint H, string Title, string Url, bool Loading);
    IUIAutomationElement? paper; nint paperOf; string paperIs = "";
    public Stand Stands(bool page) {
        var h = Front; var t = Native.Title(h); if (!page) return new(h, t, "", false);
        for (int go = 0; go < 2; go++) try {
            if (paper == null || paperOf != h || paperIs != t) { paperOf = h; paperIs = t; paper = ui.ElementFromHandle(h).FindFirst(TreeScope.TreeScope_Descendants, ui.CreatePropertyCondition(30003, 50030)); } if (paper == null) return new(h, t, "", false);
            var u = paper.GetCurrentPropertyValue(30045) as string ?? ""; return new(h, t, u, paper.GetCurrentPropertyValue(30096) is int s && (s & 0x800) != 0);
        } catch { paper = null; }          // the page it was reading is gone, so another one is there or coming
        return new(h, t, "", true);
    }
    /// After a step: notices within a moment whether something opens, and then waits until it is there. When nothing opens it costs only that moment.
    public void Arrive(Stand was, bool page, double notice, double most) {
        var t = Environment.TickCount64; double gone() => (Environment.TickCount64 - t) / 1000.0; Stand now; while (true) { now = Stands(page); if (now.H != was.H || now.Title != was.Title || now.Url != was.Url || now.Loading) break; if (gone() > notice) return; Thread.Sleep(35); }
        // A page that changes its address by itself, without loading, gets its new title a little later.
        double still = 0; while (gone() < most) { Thread.Sleep(45); var n = Stands(page); bool rest = !n.Loading && n == now && !(n.Url != was.Url && n.Title == was.Title && was.H == n.H && gone() < 1.6); if (!rest) still = gone(); now = n; if (gone() - still > .22) break; } Settle(.03, Math.Clamp(most - gone(), .2, .7), .12);
    }
    /// A quick look at the window for the moment after a click: all its words in one piece, and what stands where, for OpenChat. It gives no numbers and changes nothing that the last look found.
    (string sign, List<OpenChat.Bit> bits, string title) Glance() {
        var h = Front; var t = Native.Title(h); var w = Native.Frame(h); var o = new StringBuilder(t); List<OpenChat.Bit> l = []; if (w.W < 10 || w.H < 10) return (t, l, t);
        try {
            var all = ui.ElementFromHandle(h).FindAllBuildCache(TreeScope.TreeScope_Descendants, shown, brief); for (int i = 0, n = Math.Min(all.Length, 3000); i < n; i++) {
                var e = all.GetElement(i); int type = I(e, 30003); if (type != 50020 && !kinds.ContainsKey(type) && type != 50030 || B(e, 30019)) continue; var f = R(e); if (f.W < 2 || f.H < 2 || !f.Meets(w)) continue; var role = kinds.GetValueOrDefault(type) ?? ""; var name = One(S(e, 30005));
                if (role.StartsWith("text")) { if (Secret.Field(name)) continue; o.Append('\n').Append(S(e, 30045).Pre(200)); } else if (name.Length == 0 && role is "row" or "link") name = Inside(all, i, n, f); if (name.Length == 0) continue; o.Append('\n').Append(name.Pre(120)); l.Add(new(role, name.Pre(120), (f.MidX - w.X) / w.W * 100, (f.MidY - w.Y) / w.H * 100, (f.X - w.X) / w.W * 100));
            }
        } catch { }
        return (Calm.Of(o.ToString()), l, t);
    }
    /// The window just before a click on a row. It is read while the pointer is on its way, so that costs no time. The click waits for it.
    Task<(string sign, string heads)>? ahead; public void Ahead() => ahead = Task.Run(() => { var (s, l, _) = Glance(); return (s, OpenChat.Sign(l)); });
    /// After a click on a row in an app without an address: waits until the other chat or page is there. name: whose chat it should be, "" when it is no chat. Gives back the headlines from before the click.
    public string Turns(string name) {
        if (ahead is not { } b) return ""; ahead = null; var (was, heads) = b.Result; var h = Front; var turn = new Turning(was); var t = Environment.TickCount64; double gone() => (Environment.TickCount64 - t) / 1000.0;
        while (true) { Thread.Sleep(45); if (Front != h) return heads; var (s, l, title) = Glance(); if (turn.Over(s, name.Length == 0 ? null : OpenChat.Opened(name, heads, l, title), gone())) return heads; }
    }
    /// Whose chat is open now, or null when that can't be read. Other: the same, but only when it isn't the one that was clicked.
    public string? Chat { get { var (_, l, _) = Glance(); return OpenChat.Name(l); } }
    public string? Other(string name, string heads) { var (_, l, t) = Glance(); return OpenChat.Other(name, heads, l, t); }
    public string Places() { (double s, double x, double y)? p; lock (gate) p = photo; return p is not { } q ? "" : string.Join(' ', Things.Where(t => t.Role != "taskbar item").OrderBy(t => t.N).Take(140).Select(t => $"{t.N}:{(int)((t.Frame.MidX - q.x) / q.s)},{(int)((t.Frame.MidY - q.y) / q.s)}")); }
    /// Goes through slides or pages with a key and takes a picture of each, until nothing changes any more. Then back to where it was.
    public (List<byte[]> pics, bool end) Flip(string key, int most, Func<int, bool> step) {
        List<byte[]> pics = []; var r = Native.Frame(Front); byte[]? was = null; int moved = 0; bool end = false;
        for (int i = 1; i <= most && step(i); i++) { var m = Mark(r); if (was != null && Differs(was, m) < 6) { end = true; break; } was = m; if (Picture(true) is not { } p) break; pics.Add(p); if (i == most) break; Press(key); moved++; Settle(.28, 1.8, .3); }
        if (end && new Dictionary<string, string> { ["pagedown"] = "pageup", ["down"] = "up", ["right"] = "left" }.TryGetValue(key, out var back)) for (int i = 0; i < moved - 1; i++) { Press(back); Thread.Sleep(70); } return (pics, end);
    }

    // MARK: acting. Each returns null when it worked, or a short reason.
    public Spot? Find(int? n, double? x, double? y) { lock (gate) { if (n is { } k) return all.TryGetValue(k, out var t) ? new(t) : null; if (x is { } a && y is { } b && photo is { } p) return new(null, p.x + a * p.scale, p.y + b * p.scale); return null; } }
    /// Is it still there, and still the same thing? Pages often reuse one control for something else.
    public bool Still(Thing t) { try { _ = t.El.CurrentProcessId; } catch (NotImplementedException) { } catch { return false; } if (t.Name.Length == 0 || t.Role.StartsWith("text") || t.Name.Contains(" this whole window")) return true; var n = One(S(t.El, 30005, true)); return n.Length == 0 || n.Pre(24) == t.Name.Pre(24); }
    /// The live position, in case something moved since the last look.
    public (double x, double y) Center(Spot s) { if (s.Thing is not { } t) return (s.X, s.Y); var r = R(t.El, true); if (r.W < 2) r = t.Frame; return (r.MidX, r.MidY); }
    /// What is under a point. Chrome and all that is built on it first only guess from the frames, and know what really lies on top a moment later. So they are asked twice.
    IUIAutomationElement? Top(double x, double y) { var p = new tagPOINT { x = (int)x, y = (int)y }; var e = ui.ElementFromPoint(p); if (!Native.Class(At.H).StartsWith("Chrome_")) return e; Thread.Sleep(35); return ui.ElementFromPoint(p); }
    /// What is really under a point, so Guard can judge clicks made by position too.
    public (string role, string name, bool secure) Under(double x, double y, bool quick = false) {
        try {
            var e = quick ? ui.ElementFromPoint(new tagPOINT { x = (int)x, y = (int)y }) : Top(x, y); if (e == null || e.CurrentProcessId == me) return ("", "", false); var w = ui.ControlViewWalker;
            for (int i = 0; i < 4 && e != null; i++) { int t = I(e, 30003, true); var name = One(S(e, 30005, true)).Pre(110); if (B(e, 30019, true)) return ("text field", name, true); if (kinds.TryGetValue(t, out var k)) return (k, name, false); if (i == 3) return ("", name, false); e = w.GetParentElement(e); }
        } catch { } return ("", "", false);
    }
    public uint Owner(double x, double y) => Native.Pid(Native.GetAncestor(Native.WindowFromPoint(new() { X = (int)x, Y = (int)y }), 2));
    /// Follows the pointer while it moves, and marks the moment it presses.
    public Action<double, double>? OnMove; public Action? OnPress; public double Slow = 1;
    /// Waits while you are using the mouse or the keyboard yourself.
    public static void GiveWay() { for (int n = 0; Senses.Shared.Yours && n < 500; n++) Thread.Sleep(60); }
    /// Waits until Shift, Ctrl, Alt and the Windows key are up, because they change everything that is typed: Shift Enter would become Ctrl Shift Enter, and Backspace would take whole words. False: go said no, or it took two minutes.
    public static bool LetGo(Func<bool> go) { for (int n = 0; n < 4000 && go(); n++) { if (!new[] { 16, 17, 18, 91, 92 }.Any(k => (Native.GetAsyncKeyState(k) & 0x8000) != 0)) return true; Thread.Sleep(30); } return false; }
    /// Moves your real pointer there, quickly but visibly, the way a hand does.
    void Glide(double x, double y, bool quick = false) {
        for (int again = 0; again < 6; again++) {
            GiveWay(); if (!Native.GetCursorPos(out var a)) { Native.Move(x, y); return; } double d = Math.Sqrt(Math.Pow(x - a.X, 2) + Math.Pow(y - a.Y, 2)); if (d <= 2) return; double t = Math.Min(.3, .09 + d / 6000) * (quick ? .6 : 1) * Slow, bend = Math.Min(26, d / 14); int n = Math.Max(2, (int)(t * 120)); bool lost = false;
            for (int i = 1; i <= n; i++) { double k = (double)i / n, e = 1 - Math.Pow(1 - Math.Pow(k, 1.6), 3), lift = Math.Sin(Math.PI * e) * bend; double qx = i == n ? x : a.X + (x - a.X) * e, qy = i == n ? y : a.Y + (y - a.Y) * e - lift; if (Senses.Shared.Yours) { lost = true; break; } Native.Move(qx, qy); OnMove?.Invoke(qx, qy); Thread.Sleep(8); } if (!lost) return;          // you took the mouse: start again from where you leave it
        }
    }
    /// A point where a click really lands on it. Null: no such point is to be seen.
    (double x, double y)? Lands(Thing t) { var r = R(t.El, true); if (r.W < 2 || r.H < 2) return null; foreach (var (a, b) in points) { double x = r.X + r.W * a, y = r.Y + r.H * b; if (Hit(t, x, y)) return (x, y); } return null; }
    static readonly (double, double)[] points = [(.5, .25), (.5, .75), (.85, .25), (.15, .75), (.5, .92), (.5, .08), (.08, .5), (.92, .5)];
    bool Hit(Thing t, double x, double y) { try { var e = Top(x, y); var w = ui.RawViewWalker; for (int i = 0; i < 14 && e != null; i++) { if (ui.CompareElements(e, t.El) != 0) return true; e = w.GetParentElement(e); } } catch { } return false; }
    /// The name of another control that lies over the middle of this one and would take the click. What it belongs to itself, such as the row around a button, doesn't count.
    string? Over(Thing t) {
        try {
            var r = R(t.El, true); var e = Top(r.MidX, r.MidY); var w = ui.RawViewWalker; for (int i = 0; i < 5 && e != null; i++, e = w.GetParentElement(e)) if (kinds.TryGetValue(I(e, 30003, true), out var k)) {
                for (var (up, n) = (w.GetParentElement(t.El), 0); up != null && n < 14; up = w.GetParentElement(up), n++) if (ui.CompareElements(up, e) != 0 || n < 4 && t.Role is "row" or "option" && I(up, 30003, true) == 50003) return null;          // an open dropdown lies over the page, but Edge names what is under it
                return $"{k} “{Secret.Hide(One(S(e, 30005, true))).Pre(60)}”"; }
        } catch { } return null;
    }
    /// Brings it into sight when its middle is scrolled away under the bar of the browser, or lies under something else. Also finds the words of a link that goes over two lines, because then its middle may be empty.
    /// at: where to click. Scrolled: the page moved for it, so what was read before stands elsewhere now. Returns null when a click can land on it, or else what is in the way.
    public bool Scrolled { get; private set; }
    public string? Bring(Spot s, out (double x, double y) at) {
        Scrolled = false; at = Center(s); if (s.Thing is not { } t || t.Role is "taskbar item" or "menu item" || Hit(t, at.x, at.y)) return null; Box page; lock (gate) page = sheet; bool web = t.Away || page.W > 0 && t.Frame.Meets(page); if (page.W > 0 && !web) return null;          // the tabs and buttons of the browser itself, which only show some of theirs under the pointer
        bool away() { var r = R(t.El, true); return r.W < 2 || web && !page.Has(r.MidX, r.MidY); }
        if (!away() && Over(t) == null) { if (t.Role == "link" && Lands(t) is { } l) at = l; return null; }          // a label around it takes the click too, and some apps don't say what is under a point
        if (Lands(t) is { } p) { at = p; return null; }
        if (Pattern<IUIAutomationScrollItemPattern>(t.El, 10017) is { } q) for (int i = 0; i < 2; i++) { try { q.ScrollIntoView(); Scrolled = true; } catch { break; } Settle(.12, .8, .12); at = Center(s); if (Hit(t, at.x, at.y)) return null; if (Lands(t) is { } n) { at = n; return null; } }
        if (!web) return null;          // in other apps it isn't certain enough to refuse
        return Over(t) is { } o ? $"{o} lies over it, so nothing was clicked. Close that first, or scroll." : away() ? "It is out of sight, so nothing was clicked. Scroll to it first." : null;
    }
    static bool Invoke(Thing t) { try { if (Pattern<IUIAutomationInvokePattern>(t.El, 10000) is { } p) { p.Invoke(); return true; } if (Pattern<IUIAutomationSelectionItemPattern>(t.El, 10010) is { } s) { s.Select(); return true; } if (Pattern<IUIAutomationTogglePattern>(t.El, 10015) is { } g) { g.Toggle(); return true; } if (Pattern<IUIAutomationExpandCollapsePattern>(t.El, 10005) is { } x) { x.Expand(); return true; } } catch { } return false; }
    public string? Click(Spot s, bool right = false, bool twice = false, bool quick = false) {
        var (x, y) = Center(s); var who = Owner(x, y); if (who != me && Guard.Asking(Native.Program(who))) return "A question of Windows itself lies there, for example about a permission. Only the user can answer it. Tell them, and click nothing there.";
        if (Native.Above(At.Pid)) return "This window runs as administrator, so Windows lets no click through. Tell the user.";
        if (s.Thing is { } t && !right && !twice && who != At.Pid && !Rx.Hit("^(taskbar item|menu item)$", t.Role)) { if (who == me || who != 0) { ahead?.Wait(700); if (Invoke(t)) { OnPress?.Invoke(); return null; } if (who != me) return "Another window lies over it. Bring this one to the front with window show, or move the other one away."; } }
        else if (s.Thing != null && who == At.Pid) { if (Bring(s, out var at) is { } way) return way; (x, y) = at; }
        Glide(x, y, quick); Thread.Sleep(quick ? 12 : 30); ahead?.Wait(700); OnPress?.Invoke(); for (int i = 0; i < (twice ? 2 : 1); i++) { Native.Button(true, right); Thread.Sleep(35); Native.Button(false, right); if (twice) Thread.Sleep(50); } return null;
    }
    /// Sets a slider to a value, then reads it back. bad: why it didn't work.
    public (string? bad, string now) Slide(Thing t, string to) {
        const string keys = " Click it, then press right or left with times."; if (Native.Above(At.Pid)) return ("This window runs as administrator, so Windows lets nothing through. Tell the user.", ""); if (Pattern<IUIAutomationRangeValuePattern>(t.El, 10003) is not { } p) return ("This slider can't be set to a value." + keys, "");
        try {
            GiveWay(); double lo = p.CurrentMinimum, hi = p.CurrentMaximum; if (p.CurrentIsReadOnly != 0) return ("This slider can't be changed now.", ""); if (Reflex.Slide(to, lo, hi) is not { } v) return ($"Its value has to be a number from {Short(lo)} to {Short(hi)}.", ""); p.SetValue(v);
            double now = v; for (int i = 0; i < 6; i++) { Thread.Sleep(60); now = p.CurrentValue; if (Math.Abs(now - v) <= Math.Max((hi - lo) * .03, .001)) return (null, Short(now)); } return ($"It stands at {Short(now)} now, not at {Short(v)}." + keys, "");          // many sliders only stop at certain places
        } catch { return ("This slider took no value." + keys, ""); }
    }
    public void Drag(Spot a, Spot b) { var (px, py) = Center(a); var (qx, qy) = Center(b); Glide(px, py); Thread.Sleep(40); OnPress?.Invoke(); Native.Button(true); Thread.Sleep(90); for (int i = 1; i <= 30; i++) { double k = i / 30.0, e = k * k * (3 - 2 * k); Native.Move(px + (qx - px) * e, py + (qy - py) * e); Thread.Sleep(11); } Thread.Sleep(110); Native.Button(false); }
    public bool Press(string keys) { if (Combo.Of(keys) is not { } c || Drive.Copies(keys)) return false; GiveWay(); return Native.Press(c); }
    public void Scroll(string dir, double pages, Spot? at) {
        var w = At.Window; double x, y; if (at != null) (x, y) = Center(at); else { Native.GetCursorPos(out var p); (x, y) = w.Has(p.X, p.Y) ? (p.X, p.Y) : (w.MidX, w.MidY); } Glide(x, y, true); bool side = dir is "left" or "right"; int sign = dir is "up" or "left" ? 1 : -1; if (side) sign = -sign;
        int all = (int)(Math.Clamp(pages, .15, 6) * (side ? w.W : w.H) * .78 / 100 * 120), n = Math.Clamp(all / 60, 4, 60); for (int i = 0; i < n; i++) { if (Senses.Shared.Yours) return; Native.Wheel(sign * all / n, side); Thread.Sleep(9); }          // three lines a notch is about a hundred pixels
    }
    public (string role, string name, bool secure) Focused { get { if (Cursor is not { } c) return ("", "", false); int t = I(c, 30003, true); return (kinds.GetValueOrDefault(t) ?? (t == 50030 ? "text box" : ""), One(S(c, 30005, true)), B(c, 30019, true)); } }
    /// Can you type there? Null when the app doesn't tell.
    public bool? Editable { get { if (Cursor is not { } c) return null; int t = I(c, 30003, true); if (t is 50004 or 50016 || Term(c, true)) return true; if (Pattern<IUIAutomationValuePattern>(c, 10002) is { } v) try { if (v.CurrentIsReadOnly == 0) return true; } catch { } return t is 50030 or 50033 or 50026 or 50025 or 50032 ? null : false; } }
    string? Written { get { try { if (Cursor is not { } c || B(c, 30019, true)) return null; if (Pattern<IUIAutomationValuePattern>(c, 10002) is { } v && v.CurrentValue is { } s) return s; return Pattern<IUIAutomationTextPattern>(c, 10014)?.DocumentRange.GetText(100000); } catch { return null; } } }
    /// The field that has the cursor, and what stands in it. Null for a password, and when the app doesn't tell.
    public (string Id, string? Text) Held => Cursor is { } c ? (Id(c), Written) : ("", null); public string HeldId => Cursor is { } c ? Id(c) : "";
    /// Is there room for only one line? Then Enter, also with Shift, submits the form around it, or presses the main button of a Windows box. Browsers say it about their fields.
    public bool OneLine => Native.Class(Front) == "#32770" || Cursor is { } c && S(c, 30102, true).Contains("multiline=false", StringComparison.OrdinalIgnoreCase);
    /// Types like a keyboard. chat: a new line is Shift Enter, so nothing is sent by accident. at: the window and the field that were judged, and when. False when you went somewhere else.
    bool Type(string text, bool chat, (nint h, string field, long since)? at = null) {
        GiveWay(); var h = Front; var id = Cursor is { } c ? Id(c) : ""; if (at is { } a && (h != a.h || Senses.Shared.UserAt >= a.since && a.field.Length > 0 && id != a.field)) return false; long since = Environment.TickCount64; int k = 0;
        bool Mine() { if (Senses.Shared.Yours) GiveWay(); if (Front is var f && f != h) { if (!Start(h) || !Start(f)) return false; h = f; id = ""; } return Senses.Shared.UserAt < since || id.Length == 0 || Cursor is not { } n || Id(n) == id; }
        var all = Guard.Lines(text); if (Native.Put(h, all)) return true; bool web = Native.Class(h).StartsWith("Chrome_");
        foreach (var ch in all) { if (!web && k > 0 && k % 12 == 0) { var end = Text.Clean(all[Math.Max(0, k - 5)..k]); int i = 0; for (; i < 12 && Left(5) is { } l && !Text.Clean(l).EndsWith(end); i++) Thread.Sleep(15); if (i == 12) web = true; }          // some apps are slower than this, and mix up letters that wait
            if (k++ % 18 == 0 && !Mine()) return false; if (ch == '\n') { Native.Press(new("return", false, chat, false, false)); Thread.Sleep(20); } else if (ch == '\t') Native.Press(new("tab", false, false, false, false)); else Native.Unicode(ch); if (k % 6 == 0) Thread.Sleep(5); } return true;
    }
    /// What stands left of the cursor, a few letters, so that a new sentence fits on. Empty when the field is empty or the app doesn't tell.
    public string Before { get { try {
        if (Cursor is not { } c || B(c, 30019, true)) return ""; if (Pattern<IUIAutomationTextPattern>(c, 10014) is { } p && p.GetSelection() is { Length: > 0 } l) { var s = l.GetElement(0); var r = s.Clone(); r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, TextUnit.TextUnit_Character, -24); r.MoveEndpointByRange(TextPatternRangeEndpoint.TextPatternRangeEndpoint_End, s, TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start); return r.GetText(40) ?? ""; }
        return Written ?? "";
    } catch { return ""; } } }
    /// The last n letters left of the cursor, or fewer. Null: the app doesn't tell where the cursor is, or something is marked, which the next key would replace.
    public string? Left(int n) { try {
        if (Cursor is not { } c || B(c, 30019, true) || Pattern<IUIAutomationTextPattern>(c, 10014) is not { } p || p.GetSelection() is not { Length: > 0 } l) return null; var s = l.GetElement(0); if (s.CompareEndpoints(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, s, TextPatternRangeEndpoint.TextPatternRangeEndpoint_End) != 0) return null;
        var r = s.Clone(); r.MoveEndpointByUnit(TextPatternRangeEndpoint.TextPatternRangeEndpoint_Start, TextUnit.TextUnit_Character, -n); return r.GetText(n * 2 + 40) ?? "";
    } catch { return null; } }
    /// Types, then reads back whether the words are really there. Unsure: this app doesn't let me check.
    public Wrote Write(string text, bool chat, (nint h, string field, long since)? at = null) {
        var tail = Text.Clean(text).Suf(14); var old = Written is { } o ? Text.Clean(o) : null; var before = Mark(At.Window);
        bool? There() { if (Written is not { } w) return null; var v = Text.Clean(w); return tail.Length == 0 || v.Contains(tail) && (v != old || old?.Contains(tail) == false); }
        if (!Type(text, chat, at)) return Wrote.Moved; Thread.Sleep(140); var r = There(); if (r == false) { Thread.Sleep(260); r = There(); } if (r != false) return r == true ? Wrote.Yes : Wrote.Unsure;
        if (Written is { } n && Text.Clean(n) != old || Differs(before, Mark(At.Window)) > 3 || Drawn(Url)) return Wrote.Unsure; return Wrote.No;          // something did arrive, only not exactly this. Typing it again would double it
    }
    /// The message that is waiting in its box, and where that box is.
    public (string text, Box at)? Draft {
        get {
            try { if (Cursor is { } c && I(c, 30003, true) is 50004 or 50030 && !B(Cursor!, 30019, true) && Written is { } v && !v.Contains("://")) { var f = R(Cursor!, true); if (f.H > 24) return (v.Trim(), f); } } catch { }
            var t = Field is { } n ? Things.FirstOrDefault(x => x.N == n) : null; if (t == null) return null; try { return ((Pattern<IUIAutomationValuePattern>(t.El, 10002)?.CurrentValue ?? Pattern<IUIAutomationTextPattern>(t.El, 10014)?.DocumentRange.GetText(20000) ?? "").Trim(), t.Frame); } catch { return null; }
        }
    }
    public string To => Things.FirstOrDefault(t => t.Role == "text field" && Rx.Hit("^(to|recipients|to recipients)$", t.Name))?.Value ?? "";
    /// The words and fields around a place, the nearest first: what stands before a button, and a little of what comes after it. The bars of the browser are no part of the page.
    string Close(double x, double y) {
        List<(string s, Box f)> l; double k; lock (gate) { l = [.. words, .. latest.Values.Where(t => !t.Secure && t.Name.Length > 0 && t.Role != "taskbar item" && !Rx.Hit("^address and search|this whole window", t.Name)).Select(t => (t.Name + (t.Role.StartsWith("text") && t.Value.Length is > 0 and < 60 && !Secret.Field(t.Name) ? ": " + t.Value : ""), t.Frame))]; k = here.H == 0 ? 1 : Math.Max(1, Native.GetDpiForWindow(here.H) / 96.0); }
        double side(Box f) => Math.Max(0, Math.Max(f.X - x, x - f.Right)) / k; double up(Box f) => Math.Max(0, y - f.Bottom) / k; double down(Box f) => Math.Max(0, f.Y - y) / k;
        return string.Join("\n", l.Where(t => !t.f.Has(x, y) && side(t.f) < 420 && up(t.f) < 340 && down(t.f) < 140).OrderBy(t => side(t.f) + up(t.f) + down(t.f)).Take(30).Select(t => t.s.Pre(200))).Pre(2400);
    }
    /// What the open pop-up says, line by line, and then what else can be chosen in the window. A box of Windows has its question as plain words, not in a field.
    string Asks { get { lock (gate) return string.Join("\n", words.Where(t => pop.Has(t.f.MidX, t.f.MidY)).Select(t => t.s).Concat(latest.Values.Where(t => t.Role is not ("button" or "tab" or "taskbar item") && t.Name.Length > 0).OrderBy(t => pop.Has(t.Frame.MidX, t.Frame.MidY) ? 0 : 1).ThenBy(t => t.N).Select(t => t.Name)).Distinct()).Pre(900); } }
    /// The window of Settings is only called Settings. Which page it shows stands at the top of its right side, such as System › Display, and Guard judges by that. When nothing can be read there, it stays unknown.
    string Titled(Where w) {
        if (!(w.Bundle is "systemsettings" || w.Bundle == "applicationframehost" && w.App == "Settings") || !Rx.Hit("^settings$", w.Title)) return w.Title; List<string> l; lock (gate) { double k = Math.Max(1, Native.GetDpiForWindow(w.H) / 96.0), x = w.Window.X + w.Window.W * .22, y = w.Window.Y; bool top(Box f) => f.X > x && f.MidY > y + 34 * k && f.MidY < y + 118 * k; l = [.. words.Where(t => top(t.f)).Select(t => t.s).Concat(latest.Values.Where(t => !t.Role.StartsWith("text") && top(t.Frame) && !t.Name.Contains("whole window")).Select(t => t.Name)).Where(n => n.Length is > 1 and < 60).Distinct().Take(5)]; }
        return l.Count == 0 ? w.Title : "Settings > " + string.Join(" > ", l);
    }
    /// What Guard should know about the place around a click or a key. on: the control itself. Where it stood at the last look counts for the words around it, because those were read then.
    public Guard.Near Near(double? x = null, double? y = null, bool key = false, Thing? on = null) {
        var spot = on != null ? on.Frame : x is { } sx && y is { } sy ? new Box(sx, sy, 0, 0) : Cursor is { } cu ? R(cu, true) : default; var d = Draft; var w = At; bool b = x is { } a && y is { } c && d is { } q && q.text.Length > 0 && a > q.at.MidX && a < q.at.Right + 170 && c > q.at.Y - 30 && c < q.at.Bottom + 60;
        return new() { Text = w.Dialog ? Asks : "", Close = spot == default ? "" : Close(spot.MidX, spot.MidY), Chosen = w.Bundle == "explorer" ? Real(w.H, Chosen.FirstOrDefault() ?? "").name : null, Type = w.Bundle == "explorer" ? Real(w.H, Chosen.FirstOrDefault() ?? "").type : "", Clip = Clip, Title = Titled(w), Draft = d?.text, To = To, Beside = b && Guard.Chat(w.App, w.Url), By = b, Button = key ? Default : "", Dialog = w.Dialog, Banner = w.Url.Length > 0 && Things.Any(t => t.Role is "button" or "link" && Rx.Hit(@"^((reject|decline|refuse|deny)( all)?( cookies)?|((accept|allow) )?(only |strictly )?(necessary|essential)( cookies)?( only)?|(i )?(disagree|do not agree|don.t agree))$", t.Name)) };
    }
    /// The text on the clipboard, for Guard alone. Null: it can't be read now.
    static string? Clip { get { try { return On.Ui(() => System.Windows.Clipboard.ContainsText() ? System.Windows.Clipboard.GetText() : ""); } catch { return null; } } }
    /// The button that Enter presses in a question: the one that has the focus, or the first of the dialog.
    string Default { get { var f = Focused; if (f.role is "button" or "link" or "menu item") return f.name; return At.Dialog ? Things.Where(t => t.Role == "button" && !t.Name.Contains("whole window")).OrderBy(t => t.N).Select(t => t.Name).FirstOrDefault() ?? "" : ""; } }
    /// The place on this screen that is most likely meant for writing.
    public int? Field { get { var l = Things.Where(t => t.Role.StartsWith("text") && !t.Secure && !Rx.Hit("search|address|url|find|filter|खोज", t.Name)).ToList(); return l.Count == 1 ? l[0].N : l.Where(t => t.Role == "text box").OrderByDescending(t => t.Frame.W * t.Frame.H).FirstOrDefault()?.N; } }
    /// The names of the files that are selected in File Explorer.
    /// File Explorer hides endings such as .exe. This asks it for the open folder and finds the file itself: its full name, and "File folder" for a folder.
    /// The folder that this window of File Explorer shows.
    public static List<string> Shown(nint h) { List<string> dirs = []; try { dynamic shell = Activator.CreateInstance(System.Type.GetTypeFromProgID("Shell.Application")!)!; foreach (dynamic w in shell.Windows()) try { if ((long)w.HWND == h) dirs.Add((string)w.Document.Folder.Self.Path); } catch { } } catch { } return dirs; }
    public static (string name, string type) Real(nint h, string name) {
        if (name.Length == 0 || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0) return (name, ""); List<string> dirs = [];
        try { dynamic shell = Activator.CreateInstance(System.Type.GetTypeFromProgID("Shell.Application")!)!; foreach (dynamic w in shell.Windows()) try { if ((long)w.HWND == h) dirs.Add((string)w.Document.Folder.Self.Path); } catch { } } catch { }
        if (dirs.Count == 0) dirs = [Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Environment.GetFolderPath(Environment.SpecialFolder.CommonDesktopDirectory)]; List<string> hits = []; int folders = 0;          // the desktop is no window of its own
        foreach (var d in dirs.Where(Directory.Exists)) try { if (Directory.Exists(Path.Combine(d, name))) { folders++; hits.Add(name); } if (File.Exists(Path.Combine(d, name))) hits.Add(name); hits.AddRange(Directory.EnumerateFiles(d, name + ".*").Select(f => Path.GetFileName(f)).Where(f => Path.GetFileNameWithoutExtension(f).Equals(name, StringComparison.OrdinalIgnoreCase))); } catch { }
        hits = [.. hits.Distinct()]; return hits.Count == 1 ? (hits[0], folders == 1 ? "File folder" : "") : hits.Count > 1 ? (hits.FirstOrDefault(x => Guard.Runs(x, "row", true, "File Explorer", "explorer", "File folder") != Guard.Say.Fine) ?? name, "") : (name, "");          // several fit: the most careful one counts
    }
    public List<string> Chosen => [.. Things.Where(t => t.Role == "row" && t.Selected).Select(t => t.Name)];
    /// Chooses a command from the menu bar, one menu after the other, or an entry from a dropdown.
    public string? Menu(IReadOnlyList<string> path) {
        for (int i = 0; i < path.Count; i++) {
            var q = Text.Clean(path[i]); Thing? t = null; List<Thing> l = []; bool fits(Thing x) => x.Role is "menu item" or "button" or "tab" or "menu button" || i > 0 && x.Role is "row" or "option" && i > 0; for (int go = 0; go < 4 && t == null; go++) { if (i > 0 || go > 0) { Thread.Sleep(180); Look(); } lock (gate) l = [.. latest.Values.Where(fits).OrderBy(x => x.Role == "menu item" ? 0 : x.Role is "row" or "option" ? 1 : 2).ThenBy(x => x.Away)]; t = l.FirstOrDefault(x => Text.Clean(x.Name) == q) ?? l.FirstOrDefault(x => x.Role is "menu item" or "row" or "option" && Text.Clean(x.Name).StartsWith(q)); }
            if (t == null) { var has = string.Join(", ", l.Where(x => x.Role is "row" or "option").Take(30).Select(x => $"“{x.Name.Pre(50)}”")); if (i > 0) Press("escape"); return $"There is no “{path[i]}” in the menus here." + (i > 0 && has.Length > 0 ? $" It offers: {has}." : " Look for a button, a ribbon tab or a shortcut instead."); } if (Click(new(t), quick: true) is { } bad) return bad;
        }
        return null;
    }
}
