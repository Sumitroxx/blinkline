// Desk: the open windows, and showing, closing, minimizing and placing exactly one of them. Also starts apps.
using System.IO; using System.Diagnostics; using System.Runtime.InteropServices; using System.Text;
namespace Blinkline;

public record Win(nint H, int N, string App, string Program, uint Pid, string Title, Box Frame, bool Small);
public static class Desk {
    static readonly Dictionary<nint, (int n, DateTime at)> numbers = []; static int last;
    static readonly HashSet<string> skip = ["Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow", "TopLevelWindowForOverflowXamlIsland"];
    static readonly uint me = (uint)Environment.ProcessId;
    /// A name for people: from the program's own description, such as "Google Chrome" for chrome.exe.
    static readonly Dictionary<string, string> nice = [];
    public static string AppName(uint pid, nint h = 0) {
        var p = Native.Program(pid); if (p is "applicationframehost" && h != 0) { var t = Native.Title(h); return t.Length > 0 ? t.Split(" - ")[^1] : "App"; } lock (nice) if (nice.TryGetValue(p, out var n)) return n;
        string d = ""; try { using var q = Process.GetProcessById((int)pid); d = q.MainModule?.FileVersionInfo.FileDescription ?? ""; } catch { } d = Text.Tidy(d); if (d.Length is 0 or > 48) d = p.Length > 0 ? char.ToUpperInvariant(p[0]) + p[1..] : "App"; if (p == "explorer") d = "File Explorer"; lock (nice) nice[p] = d; return d;
    }
    /// All real windows, the front one first.
    public static List<Win> All() {
        List<Win> l = []; Native.EnumWindows((h, _) => {
            if (!Native.IsWindowVisible(h) || Native.Cloaked(h)) return true; var ex = Native.GetLong(h, -20); if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true; var owner = Native.GetWindow(h, 4); if (owner != 0 && (ex & 0x40000) == 0 && Native.IsWindowVisible(owner) && Native.Title(h).Length == 0) return true;
            var pid = Native.Pid(h); if (pid == me) return true; if (skip.Contains(Native.Class(h))) return true; var t = Native.Title(h); var f = Native.Frame(h); var icon = Native.IsIconic(h); if (t.Length == 0 || !icon && (f.W < 40 || f.H < 30)) return true;
            int n; lock (numbers) { if (!numbers.TryGetValue(h, out var x)) numbers[h] = x = (++last, DateTime.Now); n = x.n; } l.Add(new(h, n, AppName(pid, h), Native.Program(pid), pid, t, f, icon)); return true;
        }, 0);
        lock (numbers) foreach (var h in numbers.Keys.Where(h => !Native.IsWindow(h)).ToList()) numbers.Remove(h); return l;
    }
    public static int? Number(nint h) { lock (numbers) return numbers.TryGetValue(h, out var x) ? x.n : null; }
    /// A window whose title stays on this PC: of a password app, or a private window of a browser.
    public static bool Quiet(Win w) => Guard.Enter(w.Program, w.Title) != Guard.Say.Fine || Secret.Closed(w.Title);
    /// The list that goes to Claude with every look.
    public static string Report() {
        var l = All(); if (l.Count == 0) return "\nOpen windows: none"; var front = Native.GetForegroundWindow(); var o = new StringBuilder("\nOpen windows, the front one first:");
        foreach (var w in l.Take(24)) { bool shut = Quiet(w), fresh; lock (numbers) fresh = numbers.TryGetValue(w.H, out var x) && DateTime.Now - x.at < TimeSpan.FromSeconds(12) && x.n > 1; var s = Native.Screen(w.H); o.Append($"\nw{w.N} {w.App}: \"{(shut ? "(private)" : Secret.Hide(w.Title).Pre(70))}\"" + (w.Small ? " minimized" : $" {(int)w.Frame.W}x{(int)w.Frame.H} at {(int)((w.Frame.MidX - s.X) / Math.Max(1, s.W) * 100)},{(int)((w.Frame.MidY - s.Y) / Math.Max(1, s.H) * 100)}") + (w.H == front ? " (in front)" : "") + (fresh ? " (just opened)" : "")); } return o.ToString();
    }
    public static readonly string[] Actions = ["show", "close", "minimize", "maximize", "restore", "left half", "right half", "top half", "bottom half", "center"];
    public static Win? Find(int? n, string app) { var l = All(); if (n != null) return l.FirstOrDefault(w => w.N == n); if (app.Length == 0) { var f = Native.GetForegroundWindow(); return l.FirstOrDefault(w => w.H == f) ?? l.FirstOrDefault(w => !w.Small); } var q = Text.Clean(app); return l.FirstOrDefault(w => Text.Clean(w.App) == q || w.Program == q) ?? l.FirstOrDefault(w => Text.Clean(w.App).Contains(q)) ?? l.FirstOrDefault(w => Text.Clean(w.Title).Contains(q)); }
    /// Does one thing to one window, then checks that it really happened.
    public static (bool ok, string say) Act(string what, string app, int? n) {
        what = what.ToLowerInvariant(); if (!Actions.Contains(what)) return (false, "action is " + string.Join(", ", Actions)); if (Find(n, app) is not { } w) return (false, "There is no such window." + Report());
        if (Guard.Enter(w.Program, w.Title) is Guard.Say.Never no) return (false, no.Why); var name = $"{w.App} “{Secret.Hide(w.Title).Pre(50)}”"; bool ok;
        switch (what) {
            case "show": ok = Native.Front(w.H); return ok ? (true, name + " is in front") : (false, name + " did not come to the front. Another program holds it, or it runs as administrator.");
            case "close": {
                Native.PostMessageW(w.H, 0x112, 0xF060, 0); for (int i = 0; i < 20; i++) { Thread.Sleep(80); if (!Native.IsWindow(w.H) || !Native.IsWindowVisible(w.H)) return (true, name + " is closed." + Left(w)); }
                return (false, name + " is still open. It may be asking whether to save something."); }
            case "minimize": Native.ShowWindow(w.H, 6); Thread.Sleep(250); ok = Native.IsIconic(w.H); return (ok, ok ? name + " is minimized" : name + " could not be minimized");
            case "maximize": Native.Front(w.H); Native.ShowWindow(w.H, 3); Thread.Sleep(250); ok = Native.IsZoomed(w.H); return (ok, ok ? name + " fills the screen" : name + " could not be maximized");
            case "restore": Native.ShowWindow(w.H, 9); Native.Front(w.H); return (true, name + " is back to its size");
            default:
                Free(w.H); Native.Front(w.H); var a = Native.Work(w.H); double x = a.X, y = a.Y, W = a.W, H = a.H; if (what == "left half") W /= 2; else if (what == "right half") { W /= 2; x += W; } else if (what == "top half") H /= 2; else if (what == "bottom half") { H /= 2; y += H; } else { W *= .7; H *= .8; x += a.W * .15; y += a.H * .1; }
                Fit(w.H, new(x, y, W, H), a); return (true, name + " is at the " + what);
        }
    }
    static string Left(Win w) { var l = All().Where(x => x.Pid == w.Pid).ToList(); return l.Count == 0 ? "" : $" {w.App} still has {l.Count} open."; }
    /// Ctrl+W is blind: it closes whatever is in front.
    public static string? Blind() { var h = Native.GetForegroundWindow(); var p = Native.Program(Native.Pid(h)); return Rx.Hit("^(chrome|msedge|brave|firefox|opera|vivaldi|arc|code|cursor|windowsterminal|explorer|notepad)$", p) ? null : All().Count(w => w.Pid == Native.Pid(h)) > 1 ? "Several windows of this app are open, and ctrl+w closes whatever is in front. Use window close with the right w." + Report() : null; }

    // MARK: places. Where the windows were, so they can go back there, and two of them next to each other
    [StructLayout(LayoutKind.Sequential)] public struct PLACE { public int size, flags, show; public Native.POINT min, max; public Native.RECT normal; }
    [DllImport("user32")] static extern bool GetWindowPlacement(nint h, ref PLACE p); [DllImport("user32")] static extern bool SetWindowPlacement(nint h, ref PLACE p); [DllImport("user32")] static extern bool GetWindowRect(nint h, out Native.RECT r);
    /// At is where it really stood: for a window at the side of the screen, Windows itself only remembers the place it had before that. Front: it was the one in front.
    public sealed record Place(nint H, uint Pid, string App, PLACE P, Native.RECT At, bool Front) { public bool Small => P.show is 2 or 6 or 7; public bool Full => P.show == 3; public bool Same(Place o) => Small == o.Small && Full == o.Full && (Small || Full || At.Equals(o.At)); }
    public static Place? PlaceOf(nint h) { var p = new PLACE { size = Marshal.SizeOf<PLACE>() }; if (!GetWindowPlacement(h, ref p) || !GetWindowRect(h, out var r)) return null; var pid = Native.Pid(h); return new(h, pid, AppName(pid, h), p, r, Hands.Front == h); }
    static bool There(Place p) => Native.IsWindow(p.H) && Native.Pid(p.H) == p.Pid; static bool Topmost(nint h) => (Native.GetLong(h, -20) & 8) != 0;
    /// Puts a window back to where it was, then looks whether it is there. Null when it worked. Whoever is in front stays in front, unless it was this one.
    public static string? PutBack(Place p) {
        if (!There(p)) return $"The window of {p.App} is closed"; if (Guard.Enter(Native.Behind(p.H), Native.Title(p.H)) is Guard.Say.Never no) return no.Why; if (Native.IsHungAppWindow(p.H)) return p.App + " isn't answering";
        var f = Hands.Front; var q = p.P; q.size = Marshal.SizeOf<PLACE>(); q.show = p.Small ? f == p.H ? 6 : 7 : p.Full ? 3 : 4; SetWindowPlacement(p.H, ref q); bool own = !p.Small && !p.Full; if (own) { Free(p.H); Stand(p.H, p.At); }
        if (p.Front && !p.Small) Native.Front(p.H); else if (!p.Small && f != 0 && f != p.H) { if (Native.GetForegroundWindow() == p.H) Native.Front(f); if (!Topmost(f)) Native.SetWindowPos(p.H, f, 0, 0, 0, 0, 0x13); }
        for (int i = 0; i < 12; i++) { if (Native.IsIconic(p.H) == p.Small && (p.Small || Native.IsZoomed(p.H) == p.Full) && (!own || !Seen(p.At) || GetWindowRect(p.H, out var r) && Near(r, p.At))) return null; Thread.Sleep(50); } return p.App + " did not go back to its place";
    }
    static bool Near(Native.RECT a, Native.RECT b) => Math.Abs(a.L - b.L) < 17 && Math.Abs(a.T - b.T) < 17 && Math.Abs(a.R - b.R) < 17 && Math.Abs(a.B - b.B) < 17;
    /// Is that place still on a screen? One may have been unplugged. Then Windows has already found a good place.
    static bool Seen(Native.RECT r) => Native.MonitorFromPoint(new() { X = (r.L + r.R) / 2, Y = (r.T + r.B) / 2 }, 0) != 0;
    /// Twice when needed: on a screen with another scale, a window changes its size once more by itself.
    static void Stand(nint h, Native.RECT to) { if (!Seen(to)) return; for (int i = 0; i < 2; i++) { Native.SetWindowPos(h, 0, to.L, to.T, to.R - to.L, to.B - to.T, 0x14); Thread.Sleep(40); if (GetWindowRect(h, out var r) && r.Equals(to)) return; } }
    /// Neither small nor full. One that was full before it was minimized needs that twice.
    static void Free(nint h) { for (int i = 0; i < 3 && (Native.IsIconic(h) || Native.IsZoomed(h)); i++) { Native.ShowWindow(h, i == 0 && Native.IsIconic(h) ? 4 : 9); Thread.Sleep(60); } }
    /// Moves a window so that its visible edge is exactly there. Most windows have an unseen border around them, some have none. It never ends up outside of the screen.
    static void Fit(nint h, Box to, Box work) {
        static double rim(double v) => Math.Clamp(v, 0, 40);
        for (int i = 0; i < 3; i++) { if (!GetWindowRect(h, out var r)) return; var f = Native.Frame(h); double l = rim(f.X - r.L), t = rim(f.Y - r.T), g = rim(r.R - f.Right), b = rim(r.B - f.Bottom); Native.SetWindowPos(h, 0, (int)(to.X - l), (int)(to.Y - t), (int)(to.W + l + g), (int)(to.H + t + b), 0x14); Thread.Sleep(80); f = Native.Frame(h); if (Math.Abs(f.X - to.X) < 2 && Math.Abs(f.Right - to.Right) < 2 && Math.Abs(f.Y - to.Y) < 2) return; }
        var n = Native.Frame(h); var (x, y) = Layouts.Inside(new(n.X, n.Y, n.W, n.H), new(work.X, work.Y, work.W, work.H)); if ((x != n.X || y != n.Y) && GetWindowRect(h, out var o)) { Native.SetWindowPos(h, 0, (int)(o.L + x - n.X), (int)(o.T + y - n.Y), 0, 0, 0x15); Thread.Sleep(60); }
    }
    /// The open windows by name, for sentences about places, and the one that a name means.
    public static IReadOnlyList<(string App, string Program, string Title)> Names() => [.. All().Select(w => (w.App, w.Program, w.Title))];
    public static Win? Named(string name, nint not = 0) { var l = All().Where(w => w.H != not).ToList(); return Layouts.Pick(name, [.. l.Select(w => (w.App, w.Program, w.Title))]) is { } i ? l[i] : null; }
    /// What "only this window" put away, the front one first.
    static List<Place> away = []; public static bool Hidden => away.Any(p => There(p) && Native.IsIconic(p.H));
    /// Carries out a layout, see Move. was: the places of every window it moved, as they were before. When it doesn't work, nothing has moved.
    public static (bool ok, string say, List<Place> was) Lay(string how, string names) {
        List<Place> was = []; (bool, string, List<Place>) no(string why) { foreach (var p in was) PutBack(p); return (false, why, []); } var front = Hands.Front;
        switch (how) {
            case "sides": {
                var n = names.Split('\n'); if (n.Length != 2) return no("It takes two windows"); Win? it(string x, nint not) => x.Length > 0 ? Named(x, not) : All().FirstOrDefault(w => w.H == front); Win? a, b; if (n[0].Length == 0) { a = it("", 0); b = it(n[1], front); } else { b = n[1].Length == 0 ? it("", 0) : null; a = it(n[0], b?.H ?? 0); b ??= it(n[1], a?.H ?? 0); }
                if (a == null || b == null) return no("There is no open window called " + (a == null ? n[0] : n[1]) + "." + Report()); foreach (var w in new[] { a, b }) if (Guard.Enter(w.Program, w.Title) is Guard.Say.Never x) return no(x.Why); foreach (var w in new[] { a, b }) if (PlaceOf(w.H) is { } p) was.Add(p); else return no(w.App + " can't be moved.");
                var s = Native.Work(b.H == front ? front : a.H); var (l, r) = Layouts.Halves(new(s.X, s.Y, s.W, s.H)); Box left = new(l.X, l.Y, l.W, l.H), right = new(r.X, r.Y, r.W, r.H); Free(a.H); Free(b.H); Fit(a.H, left, s); Fit(b.H, right, s); if (b.H == front) { Native.Front(a.H); Native.Front(b.H); } else { Native.Front(b.H); Native.Front(a.H); }
                bool stands(nint h, Box to) { var f = Native.Frame(h); return !Native.IsIconic(h) && f.X > s.X - 3 && f.Right < s.Right + 3 && f.Y > s.Y - 3 && f.Bottom < s.Bottom + 3 && (Math.Abs(f.X - to.X) < 5 || Math.Abs(f.Right - to.Right) < 5); } foreach (var (w, to) in new[] { (a, left), (b, right) }) if (!stands(w.H, to)) return no(w.App + " could not be placed there."); return (true, "Side by side", was);
            }
            case "only": {
                if (All().FirstOrDefault(w => w.H == front) is not { } keep) return no("No window is in front."); var root = Native.GetAncestor(keep.H, 3);
                foreach (var w in All()) { if (w.H == keep.H || w.H == root || w.Small || Native.IsHungAppWindow(w.H) || Guard.Enter(w.Program, w.Title) != Guard.Say.Fine || Native.GetWindow(w.H, 4) is var o && o != 0 && Native.IsWindowVisible(o)) continue; if (PlaceOf(w.H) is { } p) { was.Add(p); Native.ShowWindow(w.H, 7); } }          // a small window that belongs to another goes with it
                Thread.Sleep(250); var gone = was.Where(p => Native.IsIconic(p.H)).ToList(); if (gone.Count == 0 && was.Count > 0) return no("The other windows could not be minimized."); if (gone.Count > 0) away = [.. gone, .. away.Where(p => There(p) && Native.IsIconic(p.H) && gone.All(g => g.H != p.H))]; Native.Front(keep.H); return (true, gone.Count < was.Count ? "Some windows can't be minimized" : "Only this window", gone);
            }
            case "back": {
                var l = away.Where(p => There(p) && Native.IsIconic(p.H)).ToList(); if (l.Count == 0) return no("No windows are put away."); foreach (var p in l) if (PlaceOf(p.H) is { } n) was.Add(n); var bad = Enumerable.Reverse(l).Select(PutBack).OfType<string>().ToList(); away = []; return bad.Count == l.Count ? (false, bad[0], []) : (true, "Windows are back", was);
            }
            default: return no("I don't know that layout.");
        }
    }

    // MARK: apps
    /// Everything in the Start menu: desktop programs and apps from the Store. Read once, then again when it is old.
    /// Reading it takes more than a second. So it is read at the start, see Helper.Start, and when it is renewed, the old one counts until the new one is there.
    static volatile List<(string Name, string Target)> apps = []; static DateTime read; static readonly Lock gate = new();
    public static List<(string Name, string Target)> Apps { get { if (apps.Count == 0) lock (gate) { if (apps.Count == 0) Renew(); } else if (DateTime.Now - read > TimeSpan.FromMinutes(5)) { read = DateTime.Now; Task.Run(() => { lock (gate) Renew(); }); } return apps; } }
    static void Renew() {
        List<(string, string)> l = []; HashSet<string> seen = [];
        try {          // the same list that the Start menu shows
            var t = Type.GetTypeFromProgID("Shell.Application"); if (t != null) { dynamic sh = Activator.CreateInstance(t)!; dynamic f = sh.NameSpace("shell:AppsFolder"); if (f != null) foreach (dynamic i in f.Items()) { string n = Text.Tidy((string)i.Name), p = (string)i.Path; if (n.Length > 0 && !Rx.Hit(@"\b(uninstall|readme|help|website|documentation)\b", n) && seen.Add(n)) l.Add((n, "shell:AppsFolder\\" + p)); } }
        } catch (Exception slip) { Slips.Note(slip); }
        foreach (var d in new[] { Environment.SpecialFolder.CommonPrograms, Environment.SpecialFolder.Programs }) try { foreach (var f in Directory.EnumerateFiles(Environment.GetFolderPath(d), "*.lnk", SearchOption.AllDirectories)) { var n = Path.GetFileNameWithoutExtension(f); if (!Rx.Hit(@"\b(uninstall|readme|help|website|documentation)\b", n) && seen.Add(n)) l.Add((n, f)); } } catch (Exception slip) { Slips.Note(slip); }
        foreach (var (n, t) in new[] { ("File Explorer", "explorer.exe"), ("Settings", "ms-settings:"), ("Notepad", "notepad.exe"), ("Calculator", "calc.exe"), ("Task Manager", "taskmgr.exe"), ("Command Prompt", "cmd.exe"), ("Windows PowerShell", "powershell.exe") }) if (seen.Add(n)) l.Add((n, t));
        apps = l; read = DateTime.Now;
    }
    /// Starts something the way a double click does. Only targets from the app list, web addresses and folders come here.
    public static string? Start(string target) { try { using var p = target.StartsWith("shell:") ? Process.Start(new ProcessStartInfo("explorer.exe", "\"" + target + "\"") { UseShellExecute = true }) : Process.Start(new ProcessStartInfo(target) { UseShellExecute = true }); return null; } catch (Exception e) { return e.Message; } }
    /// The Settings app itself. The windows of apps from the Store all belong to one program, and only what lies in them tells whose they are, in every language.
    static bool Settings(nint h) => h != 0 && Guard.Settings(Native.Program(Native.Pid(h)), Native.FindWindowExW(h, 0, "Windows.UI.Core.CoreWindow", null) is var c && c != 0 ? Native.Program(Native.Pid(c)) : "", Native.Title(h));
    /// Shows a page of Settings, see Reflex.Settings. When it is open already, Windows turns that same window to the page.
    public static string? Page(string uri) {
        static bool front() => Settings(Native.GetForegroundWindow()); if (Start(uri) is { } bad) return bad; for (int i = 0; i < 40; i++) { Thread.Sleep(100); if (front()) return null; }
        return All().FirstOrDefault(w => Settings(w.H)) is { } o && Native.Front(o.H) ? null : "Settings did not come to the front.";
    }
    /// Opens an app, or brings it back when it is running already. Nil when it worked. next: another step follows at once. Then its window has to be in front, or a text would land in the one from before.
    public static string? Open(string name, string target, bool next = false) {
        var front = Hands.Front; string? there() => next && Hands.Front == front ? name + " was started, but its window isn't in front yet, so nothing more was done. Look again in a moment." : null;
        var q = Text.Clean(name); var w = All().FirstOrDefault(w => Text.Clean(w.App) == q || w.Program == q); if (w != null) return Native.Front(w.H) ? null : name + " is open but did not come to the front.";
        var was = All().Select(x => x.H).ToHashSet(); if (Start(target) is { } bad) return bad; for (int i = 0; i < 60 && !Reins.Off; i++) { Thread.Sleep(100); var n = All().FirstOrDefault(x => !was.Contains(x.H)); if (n != null) { Thread.Sleep(150); Native.Front(n.H); return there(); } if (i > 12 && All().FirstOrDefault(x => Text.Clean(x.App) == q) is { } o) { Native.Front(o.H); return there(); } } return there();
    }
}
