namespace Blinkline;
/// A window made of invented elements goes through Sight, and every line that Claude would get is compared.
public static class SightChecks {
    sealed class Part(string id, Box f, Dictionary<int, object> p, string lines) : Sight.IPart {
        public string Id => id; public Box Frame => f; public string S(int n) => p.GetValueOrDefault(n) as string ?? ""; public bool B(int n) => p.GetValueOrDefault(n) is true; public int I(int n) => p.GetValueOrDefault(n) is int i ? i : 0; public double? D(int n) => p.GetValueOrDefault(n) is double d ? d : null; public string Lines(int last) => lines.Suf(last);
    }
    static int made; static readonly Box window = new(0, 0, 1000, 1000);
    /// kind: the number of its kind. x, y: its middle, in percent of the window. more: other properties. It can be used unless more says otherwise.
    static Part el(int kind, string name, double x, double y, string value = "", (int, object)[]? more = null, double w = 80, double h = 20, string id = "", string lines = "") {
        var p = new Dictionary<int, object> { [30003] = kind, [30005] = name, [30045] = value, [30010] = true }; foreach (var (k, v) in more ?? []) p[k] = v; return new(id == "" ? "e" + ++made : id, new(x * 10 - w / 2, y * 10 - h / 2, w, h), p, lines);
    }
    static Sight see(IEnumerable<Part?> l, string prog = "lumo", HashSet<string>? covered = null) { var all = l.ToList(); var ids = new Dictionary<string, int>(); var s = new Sight(prog, "Lumo", " (w1)", window, false, i => ids.TryGetValue(i, out var n) ? n : ids[i] = ids.Count + 1, covered ?? []); s.Walk(i => all[i], all.Count, window); return s; }
    static string[] text(Sight s) => [.. s.Lines.Skip(1).Select(x => x.Item1)];
    /// The page in a browser: it begins below the bar, and what is out of sight belongs to it as well.
    static readonly Part page = el(50030, "Lumo", 50, 55, "https://lumo.example/form?x=1", w: 1000, h: 900);
    static readonly (int, object) off = (30022, true), acts = (30031, true);
    public static void Run(Action<string, bool> check) {
        void shows(string name, IEnumerable<Part?> l, string[] want, string prog = "lumo") { var s = see(l, prog); var got = text(s); check($"what is shown: {name}" + (got.SequenceEqual(want) ? "" : ", it was " + string.Join(" / ", got)), got.SequenceEqual(want)); }

        // Everything that can be used is there, with a number, its name and its place
        foreach (var (k, role) in Sight.Kinds) { var s = see([el(k, "Harbour", 50, 40)]); check($"a {role} ({k}) is shown and has a number", text(s) is [var l] && l == $"[1] {role} \"Harbour\" @50,40" + (role == "checkbox" ? " = 0" : "") && s.Found[1] is { Name: "Harbour", Away: false } c && c.Role == role && s.N == 1); }
        shows("a plain window", [el(50020, "Your name", 20, 10), el(50004, "Name", 50, 10, "Riya"), el(50002, "Remember", 50, 20, more: [(30086, 1)]), el(50000, "Save", 50, 30, more: [(30008, true)]), null, el(50006, "A blue mug", 80, 50), el(50020, "x", 80, 60), el(50020, "7", 80, 70)],
            ["- Your name", "[1] text field \"Name\" @50,10 = \"Riya\"", "[2] checkbox \"Remember\" @50,20 = 1", "[3] button \"Save\" @50,30 (cursor here)", "- (picture) A blue mug", "- 7"]);
        check("the first line is the window, and the page after it", see([page]).Lines is [("Window: \"Lumo\" (w1)", _), ("Page: lumo.example/form", _)] && see([page]).Url == "https://lumo.example/form?x=1" && see([page]).Sheet.H == 900);
        shows("what is not there", [el(50000, "Hidden", 50, 40, more: [off]), el(50000, "Outside", 300, 40), el(50000, "Tiny", 50, 40, w: 1), el(50000, "Bold", 50, 40, more: [(30010, false)]), el(50004, "Off", 50, 40, "x", [(30010, false)])], []);
        shows("many letters", [el(50020, new string('a', 300), 50, 10), el(50004, "Note", 50, 30, new string('b', 460) + "MIDDLE" + new string('c', 300)), el(50004, "Two", 50, 60, "one\r\ntwo\rthree")], ["- " + new string('a', 200), $"[1] text field \"Note\" @50,30 = \"{new string('b', 450)} … {new string('c', 200)}\"", "[2] text field \"Two\" @50,60 = \"one⏎two⏎three\""]);

        // Private things: no value leaves, neither as a line nor with the control
        var covered = new HashSet<string>(); var closed = see([el(50004, "Password", 50, 10, "tin-roof-88", [(30019, true)], id: "pw"), el(50004, "Card number", 50, 20, "4111 1111"), el(50004, "Name", 50, 30, "Riya")], covered: covered);
        check("a password and a card number stay", text(closed) is ["[1] text field \"Password\" @50,10 (password, off limits)", "[2] text field \"Card number\" @50,20 (private, its content stays on the PC)", "[3] text field \"Name\" @50,30 = \"Riya\""] && closed.Found[1] is { Secure: true, Value: "" } && closed.Found[2].Value == "" && closed.Found[3].Value == "Riya" && closed.Hidden.Count == 1);
        check("a password that is made visible stays private", text(see([el(50004, "", 50, 10, "tin-roof-88", id: "pw")], covered: covered)) is [var again] && again.EndsWith("(private, its content stays on the PC)") && !again.Contains("tin"));

        // Below the window
        var form = see([page, el(50004, "City", 50, 40, "Pune"), el(50004, "Street", 50, 130, "Harbour Road", [off]), el(50004, "", 50, 135, "482913", [off]), el(50000, "Send", 50, 140, more: [off]), el(50000, "Imprint", 50, 400, more: [off]), el(50004, "In a corner", 50, 50, "x", [off]), el(50004, "Beside", 150, 130, "x", [off]), el(50004, "Pass", 50, 131, "secret", [off, (30019, true)])], "msedge");
        check("a form that goes on below", text(form) is ["Page: lumo.example/form", "[1] text field \"City\" @50,40 = \"Pune\"", "(Out of sight on this page. These numbers work too, without scrolling first:)", "[2] text field \"Street\" = \"Harbour Road\"", "[3] text field (filled in)", "[4] button \"Send\"", "[6] text field \"Pass\" (password, off limits)", "(end of what is out of sight)"] && form.Found[2].Away && !form.Found[1].Away && form.N == 1);
        string key = "sk-ant-" + new string('k', 60); check("a key is hidden before the line is cut", text(see([page, el(50004, "Note", 50, 130, new string('x', 140) + " " + key, [off])], "msedge")).All(l => !l.Contains("sk-ant")) && text(see([page, el(50000, "Send", 50, 130, more: [off])], "msedge")) is ["Page: lumo.example/form"]);

        // Things without a name, or that are no control by their kind
        shows("icons and what a page makes clickable", [page, el(50000, "", 50, 20, more: [(30012, "fa fa-trash-can")]), el(50000, "", 50, 25, more: [(30012, "css-1x2y3z")]), el(50020, "Open the map", 50, 30, more: [acts]), el(50026, "", 50, 40, more: [acts]), el(50020, "Blue mug", 50, 40), el(50020, "Just words", 50, 60), el(50026, "All of it", 50, 55, more: [acts], w: 900, h: 800), el(50000, "", 50, 70, w: 500)],
            ["Page: lumo.example/form", "[1] button (no name, perhaps “delete”) @50,20", "[2] button @50,25", "[3] button \"Open the map\" @50,30", "[4] button \"Blue mug\" @50,40", "- Just words"], "msedge");
        shows("the picture in a link says what it does", [page, el(50005, "", 50, 30), el(50026, "", 50, 30, more: [(30013, "upvote")])], ["Page: lumo.example/form", "[1] link \"upvote\" @50,30"], "msedge");
        shows("a bar that only listens for clicks on its buttons is no button", [page, el(50026, "", 50, 30, more: [acts], w: 700, h: 40), el(50005, "Products", 30, 30), el(50005, "Prices", 60, 30), el(50026, "", 50, 50, more: [acts], w: 300, h: 60), el(50020, "Blue mug", 50, 50), el(50000, "Add to cart", 55, 50)],
            ["Page: lumo.example/form", "[1] link \"Products\" @30,30", "[2] link \"Prices\" @60,30", "[3] button \"Blue mug, Add to cart\" @50,50", "[4] button \"Add to cart\" @55,50"], "msedge");
        shows("a grey button is named, without a number", [el(50000, "Send report", 50, 20, more: [(30010, false)]), el(50000, "Bold", 50, 30, more: [(30010, false)])], ["- The button “Send report” is grey, it can't be pressed yet"]);
        check("an entry that does nothing", see([page, el(50029, "Riya Sen", 50, 30)], "msedge").Found[1].Dull && !see([page, el(50029, "Riya Sen", 50, 30, more: [acts])], "msedge").Found[1].Dull && !see([el(50029, "Riya Sen", 50, 30)]).Found[1].Dull);

        // Lists, switches, sliders, terminals and the bar of a window
        shows("a file is one line", [el(50007, "Report", 50, 20, w: 900), el(50004, "Name", 20, 20, "Report"), el(50004, "Date", 50, 20, "11 May"), el(50004, "Size", 80, 20, "2 KB")], ["[1] row \"Report\" @50,20 · 11 May · 2 KB"], "explorer");
        shows("a link stands for its entry", [page, el(50007, "Tides", 50, 30, w: 900), el(50005, "Tides", 20, 30)], ["Page: lumo.example/form", "[2] link \"Tides\" @20,30"], "msedge");
        shows("on, off and in between", [el(50000, "Mute", 20, 30, "x", [(30041, true), (30086, 1)]), el(50000, "Loop", 40, 30, "x", [(30041, true), (30086, 0)]), el(50015, "Speed", 60, 30, more: [(30047, 1.5), (30049, 0.25), (30050, 2.0)]), el(50003, "Country", 80, 30, "India"), el(50003, "Search", 80, 60, "tides", [(30040, true)])],
            ["[1] button \"Mute\" @20,30 = on", "[2] button \"Loop\" @40,30 = off", "[3] slider \"Speed\" @60,30 = 1.5 (0.25 to 2)", "[4] menu button \"Country\" @80,30 = \"India\"", "[5] text field \"Search\" @80,60 = \"tides\""]);
        shows("a terminal", [el(50020, "PowerShell", 50, 50, more: [(30012, "TermControl")], w: 900, h: 800, lines: "PS C:\\site> dir")], ["[1] text box \"Terminal\" @50,50 = \"PS C:\\site> dir\""], "windowsterminal");
        shows("the buttons of the window itself", [el(50000, "Close", 98, 2, w: 20), el(50000, "Close", 50, 50)], ["[1] button \"Close this whole window (w1)\" @98,2", "[2] button \"Close\" @50,50"]);
        var bar = text(see(Enumerable.Range(1, 45).Select(i => el(50000, $"Tool {i}", i * 2, 5, w: 10)))); check("more than forty buttons in the bar are shortened, not left out", bar.Length == 41 && bar[40] == "More buttons in the bar: " + string.Join(", ", Enumerable.Range(41, 5).Select(i => $"[{i}] Tool {i}")));
        var full = see(Enumerable.Range(1, 900).Select(i => el(50007, $"Entry {i} " + new string('e', 80), 50, 50))); check("a window that is too long says so", text(full)[^1].StartsWith("(There is more in this window") && full.Found.Count is > 200 and < 900);

        // Menus and pop-ups over the window
        static Sight over(bool menu, params Part[] l) { var s = new Sight("lumo", "Lumo", "", window, false, i => 1, []); s.Over("Save?", new(400, 400, 200, 200), menu, () => s.Walk(i => l[i], l.Length, window)); return s; }
        check("a menu that is open", text(over(true, el(50011, "Copy", 50, 50))) is ["A menu is open here @50,50. Choose from it, or press escape to close it:", "[1] menu item \"Copy\" @50,50", "(end of the menu)"] && !over(true, el(50011, "Copy", 50, 50)).Dialog); check("a small window", text(over(false, el(50000, "Yes", 50, 50))) is ["Pop-up “Save?” @50,50:", "[1] button \"Yes\" @50,50", "(end of the pop-up)"] && over(false, el(50000, "Yes", 50, 50)).Dialog && text(over(false)).Length == 0);
        check("a question inside the page", see([page, el(50032, "Leave?", 50, 50, more: [(30012, "dialog")])], "msedge") is { Dialog: true } q && text(q)[^1] == "Pop-up “Leave?” @50,50:" && !see([page]).Dialog);
    }
}
