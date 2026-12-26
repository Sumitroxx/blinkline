// The page Blinky in the panel, from top to bottom: what it is doing now, the field to ask in, what came of your last requests, a few ideas for the app in front,
// what is planned, and the settings, folded away. Only what you write in has a frame. Everything else is set apart by space, and nothing stands there twice.
using System.IO; using System.Diagnostics; using System.Windows; using System.Windows.Controls; using System.Windows.Input;
namespace Blinkline;

public sealed class BlinkyPage : Page {
    public override string Name => "Blinky"; public override string Glyph => Glyphs.Mic; static Helper B => Helper.Shared;
    readonly StackPanel setup = new(), main = new(), task = new(), just = new(), plans = new(), options = new(); readonly WrapPanel tips = new() { Margin = new(-3, 3, -3, -3) }; readonly TextBlock line = Kit.Bold("", 15.5); readonly Field ask = new("Ask Blinky, or tell it what to do");
    Chip act = null!, more = null!; Segments flow = null!; FrameworkElement justNow = null!, trySaying = null!, planned = null!; string shown = "?", tasks = "?", done = "?", ideas = "?", list = "?"; bool wide;
    static readonly (string name, double key)[] Keys = [("Right Alt", 165), ("Right Ctrl", 163), ("F8", 119)], Flows = [("Right Ctrl", 163), ("F9", 120), ("Off", 0)]; static readonly (string name, string id)[] Tongues = [("Any", "auto"), ("English", "en"), ("हिन्दी", "hi")], Models = [("Sonnet", "sonnet"), ("Opus", "opus"), ("Haiku", "haiku")], Ears = [("Automatic", ""), ("Best", "big"), ("Small", "small")];
    static double TalkKey => Prefs.Num("talkKey", 165); static string Named((string name, double key)[] l, double k) => l.FirstOrDefault(x => x.key == k).name ?? l[0].name;

    protected override void Build() {
        act = new("Talk", Act, Glyphs.Mic); ask.Box.KeyDown += (_, e) => { if (e.Key != Key.Return) return; e.Handled = true; var t = ask.Box.Text.Trim(); if (t.Length == 0) return; ask.Box.Text = ""; Go(() => _ = B.Run(t)); }; var box = Kit.Tile(ask, 18, new(15, 12, 15, 12)); ask.Box.GotKeyboardFocus += (_, _) => box.Hover = true; ask.Box.LostKeyboardFocus += (_, _) => box.Hover = false;
        justNow = Part("Just now", just); trySaying = Part("Try saying", tips); planned = Part("Planned", plans); more = new("Settings", () => { wide = !wide; more!.On = wide; options.Show(wide); }, Glyphs.Sliders); Options(); options.Show(false);
        Put(main, Kit.Side(12, (-1, line), (0, act)).Pad(4, 2)); Put(main, task); Put(main, box, 12); Put(main, justNow, 18); Put(main, trySaying, 18); Add(setup, main, planned.Pad(4, 8, 4), Kit.Row(6, more).Pad(0, 8), options);          // reminders ring also while Blinky is off, so they always stand there
        B.Changed += Soon; AgendaDesk.Shared.Changed += Soon; Every(1, () => { if (Ear.Progress >= 0 || shown != State) Fresh(); });
    }
    /// The page closes first, so what you ask for happens in the window you came from.
    static void Go(Action f) { PanelHost.Close?.Invoke(); On.After(.25, f); }
    static void Put(StackPanel p, FrameworkElement e, double gap = 0) { if (p.Children.Count > 0) e.Margin = new(e.Margin.Left, e.Margin.Top + gap, e.Margin.Right, e.Margin.Bottom); p.Children.Add(e); }
    static StackPanel Part(string title, UIElement body) => Kit.Column(7, Kit.Soft(title, 11.5), body).Pad(4, 0, 4);
    /// A thing and one grey line about it, with what you can do on the right.
    static FrameworkElement Row(string title, string note, params UIElement[] chips) => Kit.Side(12, (-1, Kit.Lines(Kit.Bold(title.ReplaceLineEndings(" ")), Kit.Soft(note.ReplaceLineEndings(" ")).Show(note.Length > 0))), (0, Kit.Row(6, chips)));
    static string State => $"{Paths.Claude != null}{Ear.Ready}{Helper.Enabled}{(int)(Ear.Progress * 100)}";

    // MARK: settings

    /// set gives false when that can't be. Then the old choice stays.
    static (FrameworkElement row, Segments pick) Choice(string title, string note, (string name, string id)[] l, string pick, Func<string, bool> set) { string now = l.FirstOrDefault(x => x.id == pick).name ?? l[0].name; Segments? s = null; s = new([.. l.Select(x => x.name)], now, n => { if (set(l.First(x => x.name == n).id)) now = n; else s!.Pick = now; }); return (Kit.Side(12, (-1, Kit.Lines(Kit.Label(title, 13, FontWeights.Medium, 0.94), Kit.Soft(note, 11.5))), (0, s)), s); }
    static (string, string)[] Ids((string name, double key)[] l) => [.. l.Select(k => (k.name, k.key.ToString("0")))];
    void Options() {
        var rules = new Field("Your own rules, such as: always answer in Hindi", 13, true) { Height = 74 }; rules.Box.Text = Prefs.Str("helperRules"); rules.Box.LostKeyboardFocus += (_, _) => { if (rules.Box.Text.Trim() == Prefs.Str("helperRules")) return; Prefs.Set("helperRules", rules.Box.Text.Trim()); B.NewRules(); };
        var on = new Toggle("Blinky", "Listens for its key and helps on this PC. Escape stops it at once", Helper.Enabled, v => { Helper.Enabled = v; if (!v) { B.Stop(); B.Listen(false); } Fresh(); }); var says = new Toggle("Speaks", "Reads its short answers out", Prefs.Bool("speaks", true), v => Prefs.Set("speaks", v)); var learns = new Toggle("Learns", "Remembers how you say things, only on this PC", Prefs.Bool("learns", true), v => { Prefs.Set("learns", v); Learn.On = v; });
        var room = new Toggle("Room talk stays here", "While the microphone is open, talk that clearly isn't for Blinky is not sent to Claude", Helper.Filters, v => Helper.Filters = v);
        var (talk, _) = Choice("Talk key", "Hold it while you speak, or tap it to keep listening", Ids(Keys), TalkKey.ToString("0"), v => {
            int k = int.Parse(v); if (k == Helper.FlowKey) { PanelHost.Say("That is the dictation key. Change that one first"); return false; } Prefs.Set("talkKey", (double)k); Senses.Shared.TalkKey = k; flow.Pick = Named(Flows, Helper.FlowKey); Soon();
            Senses.Shared.FlowKey = Helper.FlowKey;          // it may have been off only because both were the same key
            return true; });
        (var dictate, flow) = Choice("Dictation key", "Hold it and speak, and your words are typed where the cursor is", Ids(Flows), Helper.FlowKey.ToString(), v => {
            int k = int.Parse(v); if (k != 0 && k == (int)TalkKey) { PanelHost.Say("That is the talk key already. Pick another one"); return false; } Prefs.Set("flowKey", (double)k);
            Senses.Shared.FlowKey = k;
            return true; });
        var (tongue, _) = Choice("Language", "What you speak", Tongues, Prefs.Str("tongue", "auto"), v => { Prefs.Set("tongue", v); return true; }); var (ear, _) = Choice("Speech model", "Best needs a graphics card", Ears, Prefs.Str("earModel", ""), v => { Prefs.Set("earModel", v); Fresh(); return true; }); var (model, _) = Choice("Claude model", "Sonnet is quick, Opus thinks longer", Models, Prefs.Str("helperModel", "sonnet"), v => { Prefs.Set("helperModel", v); B.NewRules(); return true; });
        Put(options, Kit.Column(4, on, says, learns, room).Pad(4, 0, 4)); Put(options, Kit.Column(11, talk, dictate, tongue, ear, model).Pad(4, 0, 4), 12); Put(options, Kit.Tile(rules, 18, new(15, 11, 15, 11)), 16); Put(options, Kit.Row(6, new Chip("Open the log", () => Open(System.IO.Path.Combine(Paths.Local, "blinky.log")), Glyphs.Text)), 10);
    }
    static void Open(string p) { try { Process.Start(new ProcessStartInfo(p) { UseShellExecute = true }); } catch { PanelHost.Say("There is nothing there yet"); } }
    static FrameworkElement Card(string title, string note, string button, Action act) => Kit.Tile(Row(title, note, new Chip(button, act, null, true)), 18, new(15, 11, 11, 11));

    // MARK: what is true now

    /// One button, for what makes sense now: stop the work, close the microphone, or talk.
    void Act() { if (B.Busy) { B.Stop(); B.Listen(false); } else B.Listen(!B.Live); }
    /// Rows are only made anew when they say something else. While you speak the page hears about every word, and a chip must not vanish under your finger.
    static bool New(ref string old, string now) { if (old == now) return false; old = now; return true; }
    protected override void Fresh() {
        if (New(ref shown, State)) {
            setup.Children.Clear(); if (!Helper.Enabled) Put(setup, Card("Blinky is off", "It doesn't listen and does nothing", "Turn on", () => { Helper.Enabled = true; Fresh(); }), 8); if (Paths.Claude == null) Put(setup, Card("1. Install Claude Code", "Blinky thinks with your own Claude. Install it, then sign in there once", "Show me how", () => Open("https://code.claude.com/docs/en/setup")), 8);
            if (!Ear.Ready) Put(setup, Ear.Progress >= 0 ? Card("Getting the speech model", $"{Kit.Bytes(Ear.Fits.Size)}. You can go on working", $"{Ear.Progress * 100:0}%", () => { }) : Card((Paths.Claude == null ? "2. " : "") + "Get the speech model", $"Your voice then stays on this PC. {Kit.Bytes(Ear.Fits.Size)}, once", "Get it", Get), 8); setup.Show(setup.Children.Count > 0);
        }
        Plans(); main.Show(Helper.Ready); if (!Helper.Ready) return; Now(); Going(); Just(); Tips();
    }
    void Now() {
        var s = B.State; if (s == Stage.Done && B.Trail.LastOrDefault() is { } l && DateTimeOffset.Now - l.At < TimeSpan.FromSeconds(8)) s = B.Live ? Stage.Listening : Stage.Off;          // what came of it stands below already
        line.Text = (s switch { Stage.Off => Ear.Ready ? $"Hold {Named(Keys, TalkKey)} and speak" + (Helper.FlowKey != 0 ? $", or {Named(Flows, Helper.FlowKey)} to dictate" : "") : "Write what you need", Stage.Listening => B.State == s && B.Heard.Length > 0 ? B.Heard : "Listening", _ => B.Line }).ReplaceLineEndings(" "); line.Foreground = Kit.White(s == Stage.Off ? 0.72 : 0.96);
        act.Title = B.Busy ? "Stop" : B.Live ? "Stop listening" : "Talk"; act.Glyph = B.Busy ? Glyphs.Stop : B.Live ? Glyphs.MicOff : Glyphs.Mic; act.On = B.Live && !B.Busy; act.Show(B.Busy || Ear.Ready);
    }
    /// The open task belongs to what it is doing now.
    void Going() {
        var g = B.Goal; bool held = g?.Phase == Goal.Step.Held; var note = g == null ? "" : g.Rest != null ? g.Rest.Say + ", goes on later" : held ? "Waits for you" : g.Phase == Goal.Step.Waiting ? $"Waits for “{g.Words}” in {g.Place}" : "Working on it"; if (!New(ref tasks, g == null ? "" : $"{g.Id}{note}{B.Busy}{B.CanTakeBack}")) return;
        task.Children.Clear(); if (g != null) Put(task, Row(g.Ask.Pre(200), note, new Chip("Go on", B.Resume, null, true).Show(held), new Chip("End", () => B.EndGoal("Stopped the task"), null, false, "End this task").Show(!B.Busy)).Pad(4, 12)); task.Show(g != null);
    }
    /// What you asked for, and what came of it.
    static string Came(Helper.Turn t) { var said = string.Join(", ", t.Said.Split('\n').Select(x => x.Trim().TrimEnd('.', ',')).Where(x => x.Length > 0)); return said is "" or "Done" && t.Did.Length > 0 ? char.ToUpper(t.Did[0]) + t.Did[1..] : said; }
    void Just() {
        var l = B.Trail.Where(t => t.Asked.Length > 0 && B.Goal?.Ask.StartsWith(t.Asked) != true).TakeLast(3).Reverse().ToList(); var last = B.LastAsked; int back = B.Busy || last.Length == 0 ? -1 : l.FindIndex(t => t.Asked == last); if (!New(ref done, $"{B.Busy}{back}{B.LastDone}{string.Join("|", l.Select(t => t.At.Ticks))}")) return; just.Children.Clear();          // it stands next to the request it takes back, which needn't be the last one
        for (int i = 0; i < l.Count; i++) {
            var t = l[i]; List<UIElement> chips = [];
            if (i == back) chips.Add(new Chip("Take back", () => B.TakeBack(), null, false, "Take back: " + B.LastDone));
            if (!B.Busy && t.Asked.Length < 300 && !Meant.Follows(t.Asked)) chips.Add(new Chip("Again", () => Go(() => B.Again(t.Asked)), null, false, "Again: " + t.Asked));          // "the second one" means nothing any more, and a longer request was kept only in part
            Put(just, Row(t.Asked, Came(t), [.. chips]), 10);
        }
        justNow.Show(l.Count > 0);
    }
    /// Words to begin with. A click only writes them into the field, so nothing happens that you didn't send.
    void Tips() {
        var h = Hands.Front; var l = Ideas.For(h == 0 ? Ideas.Kind.Other : Ideas.Of(Native.Behind(h), (Hands.Shared.At is { } w && w.H == h ? w.Url + " " : "") + Native.Title(h)), MediaNow.Playing, DateTime.Now.Hour); if (!New(ref ideas, string.Join("|", l))) return; tips.Children.Clear();
        foreach (var s in l) tips.Children.Add(new Chip(s, () => { ask.Box.Text = s; PanelHost.NeedKeys?.Invoke(); ask.Box.Focus(); ask.Box.CaretIndex = s.Length; }, null, false, "Write in the field: " + s) { Margin = new(3) });
    }
    void Plans() {
        var l = AgendaDesk.Shared.Agenda.Open.Take(4).ToList(); if (!New(ref list, string.Join("|", l.Select(e => $"{e.N} {e.At.Ticks} {e.What}")))) return; plans.Children.Clear();
        foreach (var e in l) { int n = e.N; Put(plans, Kit.Side(12, (0, Kit.Icon(e.Job ? Glyphs.Bolt : Glyphs.Bell, 13, 0.6)), (-1, Row(e.What, $"{e.At.ToLocalTime():ddd} {Kit.Time(e.At.LocalDateTime)}", new Chip("Remove", () => AgendaDesk.Shared.Cancel(n), null, false, "Remove: " + e.What)))), 10); } planned.Show(l.Count > 0);
    }
    async void Get() { var t = Ear.Fetch(); Fresh(); var bad = await t; if (bad != null) PanelHost.Say(bad.Split('\n')[0]); Fresh(); }
}
