// Sight: what of a window is shown to Claude, and how. It gets the elements one after the other, the way a screen reader does, and makes a line of each that matters, with a number when it can be used.
// Hands only fetches them. So all of these decisions can be checked without a screen, because a slip here would leave out what everything else is built on.
namespace Blinkline;

public readonly record struct Box(double X, double Y, double W, double H) {
    public double Right => X + W; public double Bottom => Y + H; public double MidX => X + W / 2; public double MidY => Y + H / 2;
    public bool Has(double x, double y) => x >= X && x < Right && y >= Y && y < Bottom;
    public bool Meets(Box o) => X < o.Right && o.X < Right && Y < o.Bottom && o.Y < Bottom;
}
/// prog: the program. mark: the number of the window, such as " (w3)". number: gives every control the number it got first. covered: the fields that have ever been one for a password.
public sealed class Sight(string prog, string title, string mark, Box window, bool box, Func<string, int> number, HashSet<string> covered) {
    /// One element. p: the number of a property in UI Automation, such as 30005 for its name. Lines: the end of what stands in it, for a terminal.
    public interface IPart { string Id { get; } Box Frame { get; } string S(int p); bool B(int p); int I(int p); double? D(int p); string Lines(int last); }
    /// A control that got a number. See Thing.
    public record Control(IPart Part, string Role, string Name, Box Frame, bool Secure, bool Selected, string Value, bool Away, string Hint, bool Dull);
    /// Every line and where it stands, the controls by their numbers, and where something private is. N: how much there is to read. Sheet: the part of a browser where the page is.
    public readonly List<(string, Box)> Lines = [($"Window: \"{title.Pre(90)}\"" + mark, default)]; public readonly Dictionary<int, Control> Found = []; public readonly List<Box> Hidden = []; public string Url { get; private set; } = ""; public bool Dialog { get; private set; } = box; public int N { get; private set; } public Box Sheet { get; private set; } int letters;
    public static readonly IReadOnlyDictionary<int, string> Kinds = new Dictionary<int, string> { [50000] = "button", [50002] = "checkbox", [50003] = "menu button", [50004] = "text field", [50005] = "link", [50007] = "row", [50011] = "menu item", [50013] = "option", [50015] = "slider", [50016] = "text field", [50019] = "tab", [50024] = "row", [50029] = "row", [50031] = "menu button", [50035] = "button" };
    public static string Short(double d) => Math.Round(d, 2).ToString(System.Globalization.CultureInfo.InvariantCulture);
    public static string One(string s) => Text.Ends(Text.Tidy(s)).Replace('\n', ' ');
    public static string Host(string u) => Uri.TryCreate(u, UriKind.Absolute, out var x) ? x.Host : "";
    static bool Typed(IPart e, int type) => type == 50004 || type == 50003 && e.B(30040); static bool Term(IPart e) => e.S(30012) == "TermControl";
    /// Does this area hold several buttons or links of its own? Then it is a bar or a card that only listens for clicks on them, and no button itself.
    static bool Holds(Func<int, IPart?> at, int i, int count, Box f) { int n = 0; for (int j = i + 1; j < Math.Min(count, i + 40) && n < 2; j++) { if (at(j) is not { } e) continue; var g = e.Frame; if (g.W < 2) continue; if (!f.Has(g.MidX, g.MidY)) break; if (e.I(30003) is 50000 or 50002 or 50003 or 50004 or 50005 or 50011 or 50013) n++; } return n > 1; }
    /// The words inside a row or a link that has no name of its own, or what its picture says when the pointer rests on it.
    public static string Inside(Func<int, IPart?> at, int i, int count, Box f) { var s = ""; for (int j = i + 1; j < Math.Min(count, i + 14) && s.Length < 90; j++) { if (at(j) is not { } e) continue; var g = e.Frame; if (!f.Has(g.MidX, g.MidY)) break; var t = One(e.S(30005)); if (t.Length == 0) t = One(e.S(30013)); if (t.Length > 0 && !s.Contains(t)) s += (s.Length > 0 ? ", " : "") + t; } return s; }
    /// Where it is in the window, in percent from the left and from the top.
    public static string Pos(Box f, Box w) => w.W < 10 || w.H < 10 ? "" : $" @{Math.Clamp((int)((f.MidX - w.X) / w.W * 100), 0, 99)},{Math.Clamp((int)((f.MidY - w.Y) / w.H * 100), 0, 99)}";
    /// A menu or a small window over it, and what is in it. walk: goes through that. When nothing is in it, it isn't mentioned.
    public void Over(string name, Box f, bool menu, Action walk) {
        int at = Lines.Count; Lines.Add(((menu ? "A menu is open here" : $"Pop-up “{name.Pre(60)}”") + Pos(f, window) + (menu ? ". Choose from it, or press escape to close it:" : ":"), f)); walk(); if (Lines.Count == at + 1) Lines.RemoveAt(at); else { Lines.Add((menu ? "(end of the menu)" : "(end of the pop-up)", default)); if (!menu) Dialog = true; }
    }
    /// Goes through the elements of the window, or of a menu over it. at: gives one, or null when it is gone. edge: what lies outside of it isn't there.
    public void Walk(Func<int, IPart?> at, int count, Box edge) {
        int dead = 0; Box held = default; string heldName = "", heldKind = ""; int size = 0, buttons = 0, heldNo = 0; List<string> small = []; List<(string s, Box f, bool button)> later = [];
        for (int i = 0; i < count && size < 26000; i++) {
            if (at(i) is not { } e) continue; int type = e.I(30003); var f = e.Frame; var name = One(e.S(30005)); var value = e.S(30045);
            if (type == 50030 && value.Contains("://")) { if (Url.Length == 0) { Url = value; Sheet = f; Lines.Insert(1, ("Page: " + Host(Url) + (Uri.TryCreate(Url, UriKind.Absolute, out var x) ? x.AbsolutePath.Pre(60) : ""), default)); } continue; }
            if (f.W < 2 || f.H < 2) continue; bool far = e.B(30022); if (far ? Sheet.W == 0 || f.MidX < Sheet.X || f.MidX > Sheet.Right || f.Bottom > Sheet.Y + 2 && f.Y < Sheet.Bottom - 2 : !f.Meets(edge)) continue; bool cls = false;
            if (type == 50032 && e.S(30012) != "" || type == 50033 && e.B(30159)) cls = true; if (cls && name.Length > 0) { Dialog = true; Lines.Add(($"Pop-up “{name.Pre(60)}”{Pos(f, window)}:", f)); }
            bool term = !far && (Term(e) || type == 50030 && Guard.Shell(prog, "")); if (term) { name = "Terminal"; value = e.Lines(1600); }
            var kind = term ? "text box" : type == 50003 && Typed(e, type) ? "text field" : Kinds.GetValueOrDefault(type) ?? (type == 50030 && e.B(30009) && !e.B(30046) && Url.Length == 0 ? "text box" : null); if ((type == 50030 || Typed(e, type)) && (f.H > 60 || Rx.Hit("message|compose|reply|comment|body|chat|prompt|write", name))) kind = kind == null ? null : "text box";
            // What a page makes clickable by itself, such as a picture or a few words, says so, although it is no button by its kind. A click on the page as a whole means nothing.
            bool within = !far && !term && Sheet.W > 0 && Sheet.Has(f.MidX, f.MidY), acts = within && e.B(30031), own2 = acts && kind == null && type is 50006 or 50020 or 50025 or 50026 && acts && kind == null && f.W * f.H < Sheet.W * Sheet.H * .3 && !(type is 50025 or 50026 && Holds(at, i, count, f)); if (own2) { kind = "button"; if (type == 50006 && name.StartsWith("To get missing image descriptions")) name = ""; }
            // In File Explorer a file is one row with its date, kind and size, not a field for each of them.
            if (prog == "explorer" && kind == "text field" && heldKind == "row" && held.Has(f.MidX, f.MidY)) { var v = One(value); if (v.Length > 0 && v != heldName && Lines.Count > 0 && Lines[^1].Item1.Length < 400) Lines[^1] = (Lines[^1].Item1 + " · " + v.Pre(60), Lines[^1].Item2); continue; }
            if (kind != null) {
                // A button that finishes something, but is grey: without a number, so nobody clicks it, and with its name, so it can be said what is still missing.
                if (!e.B(30010)) { if (!far && kind == "button" && Aim.Finishes(name) && ++dead < 5) Lines.Add((Aim.Grey(name), f)); continue; } var id = e.Id; bool secure = e.B(30019), own = !secure && kind.StartsWith("text") && (covered.Contains(id) || Secret.Field(name)); if (secure) covered.Add(id);          // a password field that shows its content for a moment stays private
                if (name.Length == 0 && (own2 || kind is "row" or "link")) name = Inside(at, i, count, f); if (name.Length == 0) name = One(e.S(30013)); if (own2 && held.Has(f.MidX, f.MidY) && heldKind is "button" or "link" && own2 && held.Has(f.MidX, f.MidY) && (name.Length == 0 || name == heldName)) continue; if (name.Length == 0 && kind is "row" || name.Length == 0 && kind == "button" && f.W > 400) continue; name = name.Pre(110);
                // The three buttons at the top act on the whole window, unlike a "Close" somewhere inside it.
                if (kind == "button" && Rx.Hit("^(close|minimi[sz]e|maximi[sz]e|restore)$", name) && f.Y < window.Y + 60 && f.X > window.Right - 200) name += " this whole window" + mark;
                // A list on a page: the entry is as wide as the page, and a click in its middle would miss the link in it. So the link stands for both.
                if (Sheet.W > 0 && !far && kind is "link" or "button" && !far && heldKind == "row" && name == heldName && held.Has(f.MidX, f.MidY) && Sheet.W > 0 && Lines.Count > 0 && Lines[^1].Item1.StartsWith($"[{heldNo}] row ")) { Found.Remove(heldNo); Lines.RemoveAt(Lines.Count - 1); N--; }
                int no = number(id); bool sel = e.B(30079), cursor = e.B(30008); if (kind is "button" or "menu item" && e.B(30041)) value = e.I(30086) switch { 0 => "off", 1 => "on", _ => "partly" }; else if (kind is "button" or "menu item") value = ""; var hint = name.Length == 0 && kind is "button" or "link" or "menu button" && name.Length == 0 ? Aim.Hint(e.S(30011), e.S(30012)) : ""; bool dull = within && kind == "row" && !acts && !e.B(30036) && !e.B(30028) && !e.B(30041) && !e.B(30009);
                Found[no] = new(e, kind, name, f, secure, sel, secure || own ? "" : value, far, hint, dull); if (!far) N++; if (own && value.Length > 0) Hidden.Add(f); if (!far) { held = f; heldName = name; heldKind = kind; heldNo = no; }
                if (!far && kind is "button" or "menu button" or "option" or "tab" or "checkbox" && !far && f.MidY < window.Y + window.H * .24 && ++buttons > 40) { small.Add($"[{no}] {name.Pre(26)}" + (value == "on" && kind == "button" ? " = on" : "")); continue; }
                var s = $"[{no}] {kind}" + (name.Length > 0 ? $" \"{name}\"" : hint.Length > 0 ? $" (no name, perhaps “{hint}”)" : "") + (far ? "" : Pos(f, window));
                if (secure) s += " (password, off limits)"; else if (own) s += " (private, its content stays on the PC)"; else if (far && kind.StartsWith("text") && name.Length == 0 && value.Length > 0) s += " (filled in)"; else if (kind.StartsWith("text") && value.Length > 0) { var t = Text.Ends(value).Replace('\n', '⏎'); s += $" = \"{(t.Length > 700 && !term ? t.Pre(450) + " … " + t.Suf(200) : t)}\""; }
                else if (kind is "checkbox") s += " = " + e.I(30086); else if (kind is "button" or "menu item" && value.Length > 0) s += " = " + value; else if (kind == "slider") { var v = value.Length > 0 ? value : e.D(30047) is { } q ? Short(q) : ""; if (v.Length > 0) s += " = " + v; if (e.D(30049) is { } lo && e.D(30050) is { } hi && hi > lo && (lo != 0 || hi != 100)) s += $" ({Short(lo)} to {Short(hi)})"; } else if (kind == "menu button" && value.Length > 0) s += $" = \"{One(value).Pre(60)}\"";
                if (cursor) s += " (cursor here)"; if (sel) s += " (selected)"; if (far) { later.Add((Secret.Hide(s).Pre(180), f, kind == "button")); continue; } Lines.Add((s, f)); size += s.Length;          // hidden first and cut then: half of a key or a card number looks like nothing
            } else if (type is 50020 or 50034 && (name.Length > 1 || name.Length == 1 && char.IsDigit(name[0])) || type == 50006 && name.Length > 3) {
                if (held.W > 0 && held.Has(f.MidX, f.MidY) && heldName.Contains(name.Pre(40))) continue; if (Lines.Count > 0 && Lines[^1].Item1 == "- " + name) continue; var s = "- " + (type == 50006 ? "(picture) " : "") + name.Pre(letters > 3500 ? 60 : 200); letters += s.Length; size += s.Length; Lines.Add((s, f)); if (letters > 40) N++;
            }
        }
        // A form is longer than the window. What else can be filled in needn't be looked for by scrolling first.
        if (later.Where(x => !x.button).ToList() is { Count: > 0 } fields) { double a = fields.Min(x => x.f.Y) - 300, b = fields.Max(x => x.f.Bottom) + 500; var l2 = later.Where(x => x.f.Y > a && x.f.Bottom < b).Take(40).ToList(); Lines.Add(("(Out of sight on this page. These numbers work too, without scrolling first:)", default)); foreach (var x in l2) Lines.Add((x.s, x.f)); Lines.Add(("(end of what is out of sight)", default)); }
        if (small.Count > 0) Lines.Add(("More buttons in the bar: " + string.Join(", ", small.Take(60)), default)); if (size >= 26000) Lines.Add(("(There is more in this window than fits here. Scroll, or use read for all of the text.)", default));
    }
}
