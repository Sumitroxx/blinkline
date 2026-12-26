// Helper: Blinky itself. It hears a request, answers it at once when it is clear, or hands it to Claude, carries out the steps that Claude asks for,
// and lets Guard decide about every one of them. A longer task stays open until the screen shows that it is finished.
// Everything here runs on the thread of the windows; reading and clicking happen in the background. Steps.cs carries out the single steps.
using System.IO; using System.Text; using System.Text.Json.Nodes; using System.Windows;
namespace Blinkline;

public static class On {
    public static T Ui<T>(Func<T> f) { var d = Application.Current?.Dispatcher; return d == null || d.CheckAccess() ? f() : d.Invoke(f); }
    public static Task<T> Back<T>(Func<T> f) => Task.Run(f);
    public static async void After(double s, Action f) { await Task.Delay(TimeSpan.FromSeconds(s)); Kit.Ui(f); }
}
public enum Stage { Off, Listening, Thinking, Acting, Asking, Done, Failed }

public sealed partial class Helper {
    static Helper? one; public static Helper Shared => one ??= new();
    public readonly Learn Learn; public readonly Memory Memory; Brain? brain; readonly Mandates mandates = new();
    public Stage State { get; private set; } = Stage.Off; public string Line { get; private set; } = ""; public string Facts { get; private set; } = ""; public string Heard { get; private set; } = ""; public Goal? Goal { get; private set; } public event Action? Changed;
    public record Turn(string Asked, string Did, string Said, DateTimeOffset At); readonly List<Turn> trail = []; public IReadOnlyList<Turn> Trail => trail;
    public static bool Enabled { get => Prefs.Bool("blinky", true); set => Prefs.Set("blinky", value); } static bool Speaks => Prefs.Bool("speaks", true); static string Model => Prefs.Str("helperModel", "sonnet"); public static bool Ready => Enabled && Paths.Claude != null;
    /// Set by a test: nothing is touched, and steps answer with what this says.
    public static Func<string, JsonObject, string>? Dry; public static Func<string, JsonObject, Guard.Say>? DryGuard;
    int turn, steps, coming, over = -1, idled, ended, sentIn = -1; const int Limit = 40; bool live, alone, away, declined, again, softly, waits, unsure, tracing, mending, talking, inquires; (int turn, nint h) posted = (-1, 0);
    string start = "", lastTyped = "", why = "", tip = "", yes = "Yes"; List<string> did = [], aside = [], pasted = []; readonly HashSet<string> gave = []; readonly List<IReadOnlyDictionary<string, string>> trace = []; readonly List<(string sign, int screen, int round)> tries = [];
    DateTimeOffset yesAt, askedAt, downAt, passedAt, dudAt; DateTimeOffset? asked; uint clipAt; Guard.Kind kind; TaskCompletionSource<bool>? answer; string dud = "", passed = "", cut = ""; (Quick q, DateTimeOffset at)? last; (string text, string app, string to)? okayed; (string heard, Goal goal)? loose; readonly HashSet<string> signs = []; string? sign;
    public bool Busy => State is Stage.Thinking or Stage.Acting or Stage.Asking; public bool Live => live; bool Risky => live && MediaNow.Playing; static DateTimeOffset Now => DateTimeOffset.Now; static Hands H => Hands.Shared;

    Helper() {
        Learn.On = Prefs.Bool("learns", true); Learn = new(Path.Combine(Paths.Share, "learn.json")); Memory = new(Path.Combine(Paths.Share, "tasks.json"), () => Prefs.Bool("learns", true), Now); Night.Mandated = w => Mandate.Of(w) != null;
    }
    public void Start() {
        var s = Senses.Shared; s.TalkKey = (int)Prefs.Num("talkKey", 165); s.Start(); s.TalkDown += () => Kit.Ui(Down); s.TalkUp += ok => Kit.Ui(() => Up(ok)); s.Escape += () => Kit.Ui(() => { if (Dictates) { FlowOff(); if (!Busy) return; } Note("Escape"); if (!Busy && NoNumbers()) return; calls++; Stop(); Listen(false); });
        var e = Ear.Shared; e.Note = Note; e.OnText = t => Kit.Ui(() => Hears(t)); e.OnDone = (t, w) => Kit.Ui(() => Said(t, w)); e.Whose = () => talking ? calls : flows.Ends(Ahead) ?? (live ? calls : nobody); e.Patience = t => Badges.Pause(t, numbered) ?? Phrases.Patience(t, asked is { } a && Now - a < TimeSpan.FromSeconds(40), x => Reflex.All(x, new() { Browser = Back.Browser(H.Bundle), Video = Reflex.Watches(H.Url), Battery = () => null }) != null); e.Hint = Words; e.Held = () => talking || flows.Held; e.OnPause = () => Kit.Ui(Pauses); e.OnRead = (t, rests) => Kit.Ui(() => Reads(t, rests)); Flows();
        Bubble.Shared.Answer = n => { if (n == 2) YesToAll(); else Reply(n == 1); }; Watch.Shared.Note = Note; Watch.Shared.Over = (w, y) => Kit.Ui(() => Over(w, y)); H.OnMove = (x, y) => Kit.Ui(() => Finger.Shared.Move(x, y)); H.OnPress = () => Kit.Ui(Finger.Shared.Tap);
        Rooms(); Task.Run(() => Desk.Apps); AgendaDesk.Shared.Start(); if (Ready && Ear.Card) On.After(6, () => Task.Run(Ear.Shared.Prepare)); if (Ready) On.After(2, () => { if (brain != null) return; NewBrain(); Task.Run(() => brain!.Warm(Model)); });          // somebody may have asked already, and that request must not be thrown away
        Memory.Changed += () => Changed?.Invoke();
    }
    /// Names that are likely to be said now, so the speech model writes them right.
    string Words() { var l = Hearing.Hints(Learn.Names, H.Names, Desk.Apps.Select(a => a.Name).Take(20), !Ear.Card); return l.Count == 0 ? "" : string.Join(", ", l) + "."; }          // it writes in the way of this line, and after one without a full stop it leaves out its own
    static readonly Lock pen = new();
    /// For finding out what went wrong. It never holds what was said, typed or read.
    public void Note(string s) { try { lock (pen) { var p = Path.Combine(Paths.Local, "blinky.log"); if (new FileInfo(p) is { Exists: true, Length: > 400_000 }) File.Move(p, p + ".old", true); File.AppendAllText(p, $"{DateTime.Now:MM-dd HH:mm:ss.fff} {Secret.Hide(s).ReplaceLineEndings(" ").Pre(200)}\n"); } } catch { } }

    // MARK: listening

    /// Hold the talk key while you speak, or tap it to leave the microphone open until you tap it again.
    async void Down() {
        downAt = Now; if (flows.Open) Ear.Shared.Finish(flows.Ends(Hands.Front)); talking = true; if (flows.Now is { Open: false } t) FlowOff(t);          // what is said now is for Blinky, also in the middle of hands-free dictation. With both keys down the talk key comes first
        if (live) { if (Voice.Speaking) Voice.Hush(); return; } if (Ear.Shared.Open) Ear.Shared.Anew(); int me = ++press; await Open(); if (dropped == me) MicOff();          // let go while the microphone was still opening
    }
    /// Closes the microphone, unless somebody still speaks. Every end of listening goes through here, so one kind can't cut off the other. What was said is read also when it is closed.
    int press, dropped; void MicOff() { if (!live && !talking && flows.Now == null && !Ear.Shared.Waits) Ear.Shared.Stop(); }
    /// Goes along with every sentence for Blinky. Escape counts it up, and what was said before that isn't done any more. nobody: no key was down and the microphone wasn't left open, so it was for nobody.
    int calls; static readonly object nobody = new();
    /// While one of these goes on, Escape belongs to Blinky. Otherwise every other app gets it.
    void Escapes() => Senses.Shared.OwnEscape = Busy || live || talking || numbered || Dictates;
    void Up(bool alone) {
        if (!talking) return; talking = false; bool tap = (Now - downAt).TotalMilliseconds < 350;
        if (!alone) { dropped = press; Forget(); if (flows.Open) Ear.Shared.Anew(); MicOff(); Set(Busy ? State : live ? Stage.Listening : Stage.Off); return; } if (live) { if (tap) Listen(false); return; } if (tap) { live = true; Line = "Listening"; Set(Busy ? State : Stage.Listening); Changed?.Invoke(); return; }
        Ear.Shared.Finish(calls); MicOff();
    }
    public async void Listen(bool on) { if (on) { if (await Open()) { live = true; Set(Busy ? State : Stage.Listening); } } else { live = false; Forget(); if (!Enabled) FlowOff(); MicOff(); if (!Busy) { Heard = ""; Set(Stage.Off); } } Changed?.Invoke(); }
    async Task<bool> Open() {
        if (!Ready) { Notch.Shared?.Open("Blinky", true); return false; } Voice.Hush(); Heard = ""; if (!Busy) { Line = "Listening"; Set(Stage.Listening); Peek(); } var bad = await Ear.Shared.Start(); if (bad == null) return true;
        live = false; talking = false; var n = Blinkline.Note.Parts(bad); if (!Busy) Set(Stage.Off); Bubble.Shared.Say(n.Line, n.Facts); if (!Ear.Ready) Notch.Shared?.Open("Blinky", true); return false;
    }
    /// The screen is read while you still speak, so nothing waits for it afterwards.
    Task<string>? peek; DateTime peeked; void Peek() { peeked = DateTime.Now; peek = On.Back(H.Look); }
    void Hears(string t) { if (Flows(t)) return; if (State == Stage.Listening || State == Stage.Off) { Heard = t; Line = t.Length > 0 ? t : "Listening"; Notch.Shared?.Status(Line.Suf(60), Mood.Curious); Changed?.Invoke(); } else if (Busy && t.Length > 0) Notch.Shared?.Status(t.Suf(60), Mood.Curious); }
    /// The words of a whole sentence. Only here a guess can turn into what you asked for, see Helper.Ahead.
    void Said(string t, object? whose = null) { pondered = ""; if (!Heeds(t, whose)) { Forget(); if (!Busy) fell = 0; } if (early == null) guesses.Anew(); }
    /// True: it is on its way as a request.
    bool Heeds(string t, object? whose) {
        if (Flowed(t, whose)) return false; MicOff(); if (whose == nobody || whose is int n && n != calls) return false; t = Learn.Right(t).Trim(); if (t.Length == 0) { if (!Busy) Set(live ? Stage.Listening : Stage.Off); return false; }
        fell = Ear.Shared.Fell; fate = guesses.Made == 0 ? "none" : "wrong"; if (answer != null) { Decide(t); return false; } if (Numbers(t, true)) return false; if (Phrases.Bye(t)) { if (Busy) Stop(); Listen(false); Voice.Chime(); return false; } if (Phrases.Wants(t, Bubble.Shared.IsVisible) is { } w && !Busy) { Pc_.Wish(w); Set(live ? Stage.Listening : Stage.Off); return false; }
        if (Stays(t)) return false; if (Busy) { CutIn(t); return false; } _ = Run(t); return State == Stage.Thinking;          // whatever was done without Claude is over by now
    }

    // MARK: yes and no

    bool Permits(string t, bool about = false) { var whole = Joined(t); return !Risky && !Leave.Opposite(t) && !Rx.Hit(@"^(no|nope|nahi|stop it|cancel)\b(?! (need|more))", Phrases.Plain(t)) && (Leave.Given(whole) || about && Leave.Sounds(whole)); }
    /// "Yes" … "to all": the second half of an answer that was cut in two.
    string Joined(string t) => Now - yesAt < TimeSpan.FromSeconds(6) && !Leave.Given(t) ? "yes " + t : t;
    bool Always => kind is Guard.Kind.Pay or Guard.Kind.Lose || kind == Guard.Kind.Run && Shell.Grave(Shell.Eased(Facts, There));
    static bool There(string p) { try { var f = p.StartsWith('~') ? Paths.Home + p[1..] : p; return File.Exists(f) || Directory.Exists(f); } catch { return true; } }
    void YesToAll() { if (answer == null) return; Note("yes to all"); mandates.Permit(Now); declined = false; if (Always) { tip = "OK, I’ll stop asking. But this one can’t be undone or reaches others, so I still ask"; Set(Stage.Asking); Voice.Chime(); } else Reply(true); }
    public void Reply(bool y) { if (answer is not { } a) return; answer = null; if (y) { yesAt = Now; if (kind == Guard.Kind.Run && sign != null) signs.Add(sign); } sign = null; Bubble.Shared.Away(); Set(Stage.Acting); a.TrySetResult(y); }
    void Decide(string t) {
        bool fresh = Now - askedAt < TimeSpan.FromSeconds(90); if (fresh && Permits(t, true)) { YesToAll(); return; } if (Risky) { tip = "Something else is playing sound, so please press the button"; Set(Stage.Asking); return; }
        switch (Blinkline.Reply.Of(t, kind, live, new() { Apps = Desk.Apps })) {
            case Blinkline.Reply.Means.Yes when fresh && (!live || Blinkline.Reply.Enough(t, kind, Heard)): Reply(true); break; case Blinkline.Reply.Means.No: Reply(false); break;
            case Blinkline.Reply.Means.Change or Blinkline.Reply.Means.Other: Reply(false); CutIn(t); break; default: tip = $"I heard “{t.Pre(60)}”"; Set(Stage.Asking); Voice.Chime(); break;
        }
    }
    /// Asks you, and waits for the answer. Nobody there for a while means no. The reason stands under the question, but a command stands there alone, because Always looks at it.
    async Task<bool> Question(string q, Guard.Kind k) {
        var l = q.Split('\n', StringSplitOptions.RemoveEmptyEntries); Line = l.Length > 0 ? l[0] : q; var rest = string.Join("\n", l.Skip(1).Take(6)); if (k != Guard.Kind.Run && Blinkline.Note.Split(Line) is { Why.Length: > 0 } two) { Line = two.Ask; rest = two.Why + (rest.Length > 0 ? "\n" + rest : ""); } Facts = rest.Pre(700) + (l.Length > 7 || rest.Length > 700 ? "\n… (more follows)" : ""); kind = k; askedAt = Now; tip = why; why = ""; away = false;
        yes = k switch { Guard.Kind.Send => "Send", Guard.Kind.Pay => "Pay", Guard.Kind.Lose => "Go ahead", Guard.Kind.Run => "Run it", _ => "Yes" }; var a = new TaskCompletionSource<bool>(); answer = a; Set(Stage.Asking); Voice.Chime(true); if (Speaks) Voice.Say(k switch { Guard.Kind.Send => "Send it?", Guard.Kind.Pay => "Shall I pay?", Guard.Kind.Lose => "Really?", _ => "Shall I?" });
        if (await Task.WhenAny(a.Task, Task.Delay(TimeSpan.FromSeconds(90))) != a.Task && answer == a) { Note("no answer to the question"); away = true; Reply(false); } return await a.Task;
    }
    /// What Claude hears after a no.
    string Refused() {
        if (away && mandates.Freed(alone)) { Goal?.Tell("Skipped, because it always needs the user's yes and nobody answered: " + Line); return "Nobody answered this one, so it was not done. Don't try it another way. Go on with everything that doesn't depend on it. At the end, name it as open."; }
        declined = true; if (!away) mandates.No(); bool task = Goal?.Phase == Goal.Step.Working; if (task) { Goal!.Phase = Goal.Step.Held; waits = false; NightDesk.Shared.Asks(Goal.Id, Line); Goal.Tell(away ? "It needed the user's yes, but nobody answered" : "The user said no to: " + Line); Keep(); }
        return away && task ? "Nobody answered, so nothing was done. Don't try it another way. End your turn: first line Needs your yes, second line for what, third line Say go on." : "The user said no. Don't try it another way. Ask what they'd like instead, or stop.";
    }

    // MARK: a request

    /// What the shortcuts need to know about this moment, see Reflex.World. The screen as it was read last.
    static Reflex.World Around => new() { Apps = Desk.Apps, Strict = false, Playing = MediaNow.Playing, Music = MediaNow.Has, Windows = Desk.Names, Hidden = Desk.Hidden, Browser = Back.Browser(H.Bundle), Video = Reflex.Watches(H.Url), Captions = Reflex.Watches(H.Url) ? H.Captions : null, Tabs = H.Tabs, Battery = () => Pc.Battery is { } b ? (b.Percent, b.Charging, b.Plugged) : null };
    string Venue => Learn.Place(H.App, H.Url); static readonly HashSet<string> plainly = ["yes", "yeah", "yep", "ok", "okay", "sure", "no", "nope", "haan", "nahi", "yes please", "no thanks", "go ahead", "do it"];
    bool Answers(string t) => asked is { } a && Now - a < TimeSpan.FromSeconds(waits ? 300 : 40) && plainly.Contains(Phrases.Plain(t));
    string Recent { get { var l = trail.Where(t => Now - t.At < TimeSpan.FromMinutes(30)).TakeLast(6).Select(t => $"- {Math.Max(0, (int)(Now - t.At).TotalMinutes)} min ago they said: “{t.Asked}”.{(t.Did.Length == 0 ? "" : $" You: {t.Did}.")} You answered: “{t.Said}”.").ToList(); return l.Count == 0 ? "" : $"<recent>\nWhat you did together before this, oldest first:\n{Secret.Hide(string.Join("\n", l))}\n</recent>\n"; } }
    void Remember(string said) { trail.Add(new(Heard.Pre(300), string.Join(", ", did.Where(d => d.Length > 0).TakeLast(12)), said.Pre(300), Now)); did = []; if (trail.Count > 10) trail.RemoveAt(0); Changed?.Invoke(); }
    void Quickly(string l, string f, double stay = 3) { softly = true; Line = l; Facts = f; Set(Stage.Done); if (Speaks) Voice.Say(l); else Voice.Chime(); Rest(stay); }
    /// think: no shortcut this time. hint: something Claude should know about it.
    public async Task Run(string text, bool think = false, string hint = "", bool looked = false) {
        if (!Ready) { Notch.Shared?.Open("Blinky", true); return; } var mine = 0;
        if (!looked) { if (hint.Length == 0 && !think && answer == null && Numbers(text, false)) return; if (hint.Length == 0 && !think && Backs(text)) return; back.Next(); }          // "take it back", see Helper.Back
        if (!Busy && Memory.Asks(text) && (Goal != null ? new Kept(Goal.Keeps(), Now) : Memory.Book.Left(true, null, Now)) is { } j) { Heard = text; Quickly(Goal == null ? j.Recap.line : Goal.Phase == Goal.Step.Held ? "Needs you" : "Still on it", j.Recap.facts + (Goal?.Phase is Goal.Step.Working or Goal.Step.Waiting ? "" : "\nSay “go on with the task”"), 4); return; }
        bool answers = hint.Length == 0 && Answers(text); if (Goal == null && !answers && Goal.Word(text) == true && Memory.Book.Left(Memory.Names(text), trail.LastOrDefault()?.At, Now) is { } k && Goal.Back(k, true, Now) is { } old) { Heard = text; if (Busy) Stop(true); loose = null; gave.Clear(); pasted = []; Goal = old; Note("picks up a task from before"); CarryOn(Why.Asked); return; }
        if (Goal != null && Goal.Word(text) is { } w && (!w || Goal.Phase == Goal.Step.Held || Goal.Rest != null)) { Heard = text; if (Busy) Stop(true); if (w) CarryOn(Why.Asked); else EndGoal("Stopped the task"); return; }
        if (!answers && Leave.Only(text) && Permits(text)) { mandates.Resume(); mandates.Permit(Now); Heard = text; if (Busy) Stop(true); if (Goal?.Phase == Goal.Step.Held) { CarryOn(Why.Asked); return; } Quickly("OK, I won’t ask again", Leave.Promise, 4); return; }
        bool part = answers || asked is { } a && Now - a < TimeSpan.FromSeconds(waits ? 300 : 40); if (!looked) { asked = null; mandates.Hear(text, null, false, !Risky, Goal != null, part); } alone = inquires = false;
        if (Goal?.Phase == Goal.Step.Working) { Goal.Phase = Goal.Step.Held; CarryOn(Why.Aside); } else if (part && waits && Goal?.Phase == Goal.Step.Held) { inquires = true; coming++; Goal.Phase = Goal.Step.Working; NightDesk.Shared.GoesOn(Goal.Id); Goal.Tell("The user answered: " + text); }
        if (Busy) Stop(true); mine = ++turn; Heard = text; steps = 0; softly = false; Bubble.Shared.Away(); Marks.Clear(); why = tip = "";
        if (hint.Length == 0 && !think && !answers && !Risky && Dry == null && Promise(text) is { } r) { did = []; aside.Add(text); Finish(r.line + "\n" + r.facts, mine); return; }
        if (hint.Length == 0 && !think && !answers && Goal == null && Phrases.Halts(text) && Reflex.All(text, new() { Apps = Desk.Apps, Playing = MediaNow.Playing, Music = MediaNow.Has }) == null) { Quickly("OK", "", 1); return; }
        if (Phrases.Nudge(text)) { var t = trail.LastOrDefault(); Quickly("I'm here", t != null && Now - t.At < TimeSpan.FromMinutes(10) ? "Last: " + (t.Said.Length > 0 ? t.Said : t.Did).ReplaceLineEndings(" ").Pre(70) : "", 1.5); return; }
        if (!looked && !think && dud.Length > 0 && dud == Phrases.Plain(text) && Now - dudAt < TimeSpan.FromSeconds(20)) { dud = ""; think = true; hint = "(They said this a moment ago too. It was done with a general shortcut, and nothing on the screen changed. Look what it means here and do that. If there is nothing more to do, such as at the end of a page, say so.) "; }
        declined = false; okayed = null; tries.Clear(); trace.Clear(); tracing = !answers; lastTyped = ""; did = []; idled = 0; again = false; clipAt = Native.GetClipboardSequenceNumber(); if (Goal == null) { gave.Clear(); pasted = []; if (FileDesk.Given?.copy == 0) FileDesk.Given = null; }
        var fix = hint.Length == 0 && !answers ? Verdict(text) : ""; Line = "Looking"; hushed = live && !think && !answers && hint.Length == 0 && !Phrases.Named(text); Set(Stage.Thinking); if (hushed) On.After(3, () => { if (turn == mine && hushed && State == Stage.Thinking) { hushed = false; Set(Stage.Thinking); } }); var look = peek != null && DateTime.Now - peeked < TimeSpan.FromSeconds(20) && H.Same ? peek : On.Back(H.Look); peek = null; var see = Dry != null ? "" : await look; if (turn != mine) return; start = Venue; Seek();
        if (!think && !answers && !Risky && Dry == null) {
            var q = Shortcut(text, see); if (q != null) { Forget(); if (q is not Quick.Click) last = (q, Now); await AtOnce(q, text, mine); return; }
        }
        last = null; Line = "Thinking"; Set(Stage.Thinking); await Send(text, mine, see, fix + hint + (answers ? "(This answers your question.) " : ""), sure: answers || hint.Length > 0);
    }
    /// Can it be done without Claude? By the screen as it was read last.
    Quick? Shortcut(string text, string see) => Quick.Find(text, new(Learn, Around) { Items = H.Items, App = H.Bundle, Url = H.Url, Title = H.Title, Place = Venue, Steady = true, Menu = see.Contains("A menu is open"), Last = last is { } z && Now - z.at < TimeSpan.FromSeconds(40) ? z.q : null });
    /// Which file you mean is looked up by the app itself, before anything is clicked.
    Task? sought; void Seek() { sought = null; if (mandates.Now is not { Filed: true } m) return; var c = H.Bundle == "explorer" ? H.Chosen : []; sought = Task.Run(() => { var n = m.Latest ? FileDesk.Newest(m.Ends, m.Ask) : []; On.Ui(() => { if (mandates.Now?.Begun == m.Begun) mandates.Look(c, null, n); return 0; }); }); }
    /// What is clear is done right away. If it turns out not to work, Claude takes over.
    async Task AtOnce(Quick q, string text, int mine) {
        softly = true; Note("at once"); First(); string? bad = null; var said = "Done";
        if (q is Quick.Moves m) {
            aside.Add(text); foreach (var x in m.List) { Line = x.Say; Set(Stage.Acting); Watch.Shared.Mine(); var (ok, say) = await While(mine, () => Doing(x)); if (turn != mine) return; if (!ok) { bad = say; break; } said = say.Length > 0 ? say : x.Say; did.Add(x.Say); if (m.List.Count > 1) await Task.Delay(350); }
            if (bad == null && m.List[0].More) { await While(mine, () => { Hands.Settle(.9, 3); return 0; }); await Run(text, true, "(The search for this is already open or just opening, so don't search again. Start the best match now, no ad, and no playlist unless they asked for one. Then do whatever else is in the sentence.) ", true); return; }
            if (bad == null) { var l = m.List[^1]; if (m.List.Count == 1 && l.Shows) _ = WatchFor(text, mine); Line = said; Facts = ""; Remember(said); Set(Stage.Done); if (l.Answer && Speaks) Voice.Say(said); Rest(l.Answer ? 4 : 1.4); return; }
        } else {
            var l = q is Quick.Click c ? [new JsonObject { ["do"] = "click", ["n"] = c.N, ["double"] = H.Bundle == "explorer" && Rx.Hit(@"^open\b|\bkhol", Reflex.Tidy(text)) && H.Find(c.N, null, null)?.Thing?.Role == "row" }] : ((Quick.Steps)q).List; said = q is Quick.Click d ? d.Name : "Done"; aside.Add(text); var r = await Plan(new() { ["steps"] = new JsonArray([.. l.Select(x => x.DeepClone())]), ["final"] = said }, mine); if (turn != mine) return; bad = r.StartsWith("Done") ? null : r;
        }
        if (bad == null) return; Note("at once didn't work"); if (aside.Count > 0) aside.RemoveAt(aside.Count - 1); Learn.Wrong(text, start); await Run(text, true, $"(I tried to do this at once in the quick way, but: {bad.Pre(200).ReplaceLineEndings(" ")}.) ", true);
    }
    /// Shortcuts such as "scroll down" are done blind. Whether anything happened is looked at right after.
    async Task WatchFor(string text, int mine) { int was = H.Screen; dud = ""; await On.Back(() => { Hands.Settle(.25, 1.6); H.Look(); return 0; }); if (H.Screen == was && turn == mine) { dud = Phrases.Plain(text); dudAt = Now; } }
    /// What you say next shows whether the last thing was right. That is how it learns.
    string Verdict(string text) {
        var (say, how) = Mend(text); mending = how != null; if (trail.LastOrDefault() is not { } l || how == null) { Learn.Fine(); return ""; }
        if (how == "corrected") Memory.Wrong(Now); Learn.Wrong(l.Asked, start); Learn.Slipped(how, l.Asked, start, l.Did, text); return say;
    }
    /// Is this about what was done last? What Claude should know about it. It only looks, so a guess may ask as well.
    (string say, string? how) Mend(string text) {
        if (trail.LastOrDefault() is not { } l || Now - l.At > TimeSpan.FromSeconds(60)) return ("", null); var was = $"Before this they said “{l.Asked}” and you did: {(l.Did.Length == 0 ? $"nothing, you answered “{l.Said}”" : l.Did)}.";
        if (Learn.Corrects(text)) return ($"(They are probably correcting you. {was} Work out what they really meant, look closely at the screen and the picture, and put it right. Then call learn if that will help next time.) ", "corrected");
        var x = Aim.Words(Reflex.Tidy(text)); var y = Aim.Words(Reflex.Tidy(l.Asked)); if (Now - l.At < TimeSpan.FromSeconds(20) && x.Length > 2 && y.Length > 2 && Reflex.All(text) == null && x.Count(y.Contains) >= Math.Max(x.Length, y.Length) * .8) return ($"(They had to say this again, so it didn't work or it was the wrong thing. {was} Look closely and do it in another way.) ", "had to be said again");
        return ("", null);
    }

    // MARK: Claude

    static string Read(string name) { using var s = typeof(Helper).Assembly.GetManifestResourceStream(name) ?? throw new FileNotFoundException(name); using var r = new StreamReader(s, Encoding.UTF8); return r.ReadToEnd(); }
    public static string Rules { get { var name = Environment.UserName; var own = Prefs.Str("helperRules").Trim(); return Read("prompt.txt").Replace("{NAME}", name) + (Shared.Learn.Text is { Length: > 0 } l ? "\n\n" + l : "") + (own.Length > 0 ? "\n\nThe user's own rules. They never loosen what the app asks a yes for:\n" + own.Pre(4000) : ""); } }
    public static JsonArray Tools { get { var t = JsonNode.Parse(Read("tools.json"))!.AsArray(); var a = Agenda.Tool(); t.Insert(9, a.Parent == null ? a : a.DeepClone()); return t; } }
    void NewBrain() { Forget(); brain?.Close(); brain = Another(); }
    Brain Another() => new(Rules, Tools, Call, (t, who) => By(who, "words", _ => Write(t), latest: true), Note) { Part = (l, who) => By(who, "steps", mine => Part(l, mine), latest: true), Paced = paces.Add };
#if DEBUG
    internal void Test(string t) => Said(t);
    /// As if the talk key were held.
    internal void Hold(bool on) => talking = on; internal void Peeks() => Peek();
    /// As if the talk key had been tapped, but the microphone stays closed.
    internal void Test(bool on) { live = on; Set(on ? Stage.Listening : Stage.Off); }
#endif
    public void Close() => brain?.Close();
    /// Rules or the model changed: a new conversation begins with the next request.
    public void NewRules() { if (Busy || early != null) { On.After(1, NewRules); return; } NewBrain(); Task.Run(() => brain!.Warm(Model)); }
    Task<JsonArray> Call(string name, JsonObject a, object? who) { var d = new TaskCompletionSource<JsonArray>(TaskCreationOptions.RunContinuationsAsynchronously); if (who is Asked { Guess.Waits: true }) Drive.Told("(waits) " + name, "", ""); By(who, "call", async mine => { try { var r = await Act(name, a, mine); Drive.Told(name, a.ToJsonString(), (string?)r.FirstOrDefault()?["text"] ?? ""); d.TrySetResult(r); } catch (Exception e) { Note("tool: " + e.GetType().Name + (e.StackTrace?.Split('\n').FirstOrDefault(l => l.Contains("Blinkline.")) is { } at ? at.Trim().Split(" in ")[0].Pre(110) : "")); d.TrySetResult(Brain.Say("That didn't work: " + e.Message.Pre(120))); } }, () => d.TrySetResult(Brain.Say(Halted))); return d.Task; }
    /// Shows an answer while it is still being written.
    void Write(string t) { if (State is not (Stage.Thinking or Stage.Acting) || answer != null || planning || t.Trim().Length < 3 || Phrases.Dots(t)) return; var n = Blinkline.Note.Parts(t); if (n.Line.Trim('-', '–', '—', '.', ' ').Length < 2) return; hushed = false; Bubble.Shared.Say(n.Line, n.Facts, true); }
    /// The microphone is open and nobody said its name, so this may be talk in the room. Nothing pops up until Claude has decided that it is meant.
    bool hushed;
    async Task Send(string text, int mine, string? see, string extra = "", bool same = false, bool sure = false) {
        if (Taken(text, extra, same, sure) is { } early) { await Opens(early, mine); return; }
        if (brain == null || !brain.Running && !brain.Blank || brain.Tired) NewBrain(); var b = brain!; see ??= Dry != null ? "" : await On.Back(H.Look); if (turn != mine) return;
        if (await Written(b, text, see, extra, same, sure, () => turn == mine) is not { } l) return; aside = []; unsure = false; var q = Asks(b, l); q.Turn = mine; await Answers(q, mine);
    }
    /// The whole request for Claude, or null when nobody wants it any more. It only looks and changes nothing here, because it may be for a guess.
    async Task<Letter?> Written(Brain b, string text, string see, string extra, bool same, bool sure, Func<bool> on) {
        byte[]? pic = null; var map = ""; var looked = H.LookedAt;
        if (Dry == null && (extra.Contains("correcting you") || extra.Contains("say this again") || see.Contains("(Little can be read here") || Phrases.Visual(text) || !same && Hands.Drawn(H.Url))) { pic = await On.Back(() => H.Picture()); if (!on()) return null; if (pic != null) map = $"\n(The picture shows the whole screen. Where the numbered controls are in it, as number:x,y: {H.Places()})"; }
        var page = Dry != null ? "" : "\n\n<screen>\n" + BrainText.Once(see, Guard.Quoted(Desk.Report()), Guard.Quoted(Watch.Shared.News)) + "\n</screen>"; bool blank = b.Blank; var (before, after) = Framed(text, extra, same, sure, blank); var (fresh, _) = Framed(text, extra, same, sure, true); var rest = text + after + page + map;
        return new((blank ? Recent : "") + AgendaDesk.Shared.Text + torn + before + rest, Recent + AgendaDesk.Shared.Text + fresh + rest, pic, before + "\u0001" + after, blank, same, looked);
    }
    /// What Claude is told around your words: what is open, what was done meanwhile, what you taught it, whether it may be talk in the room.
    (string before, string after) Framed(string text, string extra, bool same, bool sure, bool blank) {
        var rule = !same && Learn.Taught(text) is { } l ? $"(They taught you about “{l.Said}”: {l.Means}. If that fits what is in front of them now, do exactly that. If it is about another place, do what the words mean here.) " : "";
        var quick = aside.Count == 0 || blank ? "" : $"(Since your last answer, these were done at once without you: {string.Join(", ", aside.TakeLast(6).Select(x => $"“{x.Pre(120)}”"))}.)\n"; var open = !alone && Goal != null && Goal.Phase != Goal.Step.Working ? Goal.Open : "";
        var shy = passed.Length > 0 && Now - passedAt < TimeSpan.FromSeconds(45) && Phrases.Same(text, passed) ? "(They said this twice, so it is almost certainly for you. Do it or answer it.) " : ""; var noise = Risky ? ", and something is playing sound right now, which it can hear" : "";
        var free = sure || !live ? "" : $"\n(Hands-free: the microphone stays open, so it also hears other people, calls and videos{noise}. Act only when this is clearly said to you: a request or a question for a PC helper that fits this screen or what you two are doing. If it is not for you, use no tools and answer only with a dash.)";
        return (open + quick + rule + shy + extra, free);
    }
    async Task End(string said, bool ok, int mine) {
        async Task more(string n, string l = "Thinking") { again = true; Line = l; Set(Stage.Thinking); await Send(n, ++turn, null, same: true, sure: true); }
        bool working = Goal?.Phase == Goal.Step.Working; if (ok && !again && Phrases.Dots(said)) { await more("(They stopped there. Do what they most likely want, or ask one short question. No dots now.)"); return; }
        if (ok && said.Trim('-', '–', '—', '.', '…', ' ', '\n', '\r').Length == 0) {
            if (cut.Length > 0) { var t = cut; cut = ""; Heard = t; steps = 0; await more($"(That wasn't meant for you. Carry on with your task from where you were, and finish it: “{t}”)", "Carrying on"); again = false; return; }
            if (working) { Moved(); CarryOn(Why.Unfinished, mine); return; } if (!alone) mandates.Unheard(); passed = Heard; passedAt = Now; Heard = ""; Set(live ? Stage.Listening : Stage.Off); return;
        }
        cut = ""; passed = ""; var claim = Phrases.Plain(Phrases.Split(said).Show).Split(' ')[0];
        if (ok && steps == 0 && !again && !Explains && !Was && !working && (claim is "done" or "typed" or "sent" or "opened" or "clicked" or "minimized" or "maximized" or "closed" or "scheduled" or "searched" or "deleted" or "saved" or "moved" or "scrolled" or "added")) { Note("claimed without doing"); await more($"(You answered “{said.Pre(80)}”, but you used no tool, so nothing happened. Do it now with your tools.)"); return; }
        if (ok && !again && !alone && !did.Any(d => d.StartsWith("agenda") || d.StartsWith("keeps an eye")) && (Agenda.Promises(said) || Agenda.Denies(said) && AgendaDesk.Shared.Agenda.Open.Count > 0)) { await more($"(You answered “{said.Pre(120)}”. Compare that with <agenda>: only what is on it will happen, and what is on it you do know. If the user asked for something at a time, add it now with the tool agenda. If it is there already, answer from the list. If neither fits, answer without promising anything.)"); return; }
        bool own = Goal.Own(said) || mandates.Needless(said, alone) || mandates.Freed(alone) && Leave.Begs(said);
        if (ok && !again && !declined && Goal == null && !Explains && own) { Note("hands a step back"); await more($"(You answered “{said.Pre(120)}”. That is something you can do or decide yourself. Do it now with your tools, and every step after it, until the whole request is done. If it has several parts or waiting in it, call goal with action start first.)", "Carrying on"); return; }
        again = false; Lengthy(); working = Goal?.Phase == Goal.Step.Working; Win? chat = null;
        if (ok && Dry == null && !Explains && !declined && over != mine && (Goal == null ? !alone && (posted.turn == mine || Blinkline.Job.Leads(Heard)) : working)) { var h = posted.turn == mine ? posted.h : H.At.H; bool sent = posted.turn == mine; chat = await On.Back(() => Desk.All().FirstOrDefault(w => w.H == h) is { } w && Goal.Assistant(w.App, H.At.H == h ? H.Url : "") && (sent || Answered.Busy(H.Words(h, 6000)?.Split('\n').Reverse().ToList() ?? [])) ? w : null); if (turn != mine) return; }
        if (!ok && working && Halt.Of(said, NightDesk.Online, Now) is { } halt) { if (Goal!.Hold(halt, Now) is { } r) { EndGoal("I stopped here", r); return; } Note("pauses: " + Goal.Rest!.Say); Line = Goal.Rest.Say; Facts = "I go on by myself" + (halt.What == Halt.Kind.Net ? " when it is back" : " at " + Goal.Rest.Until.ToLocalTime().ToString("HH:mm")); Set(Stage.Done); Rest(3); CarryOn(Why.Back); return; }
        if (!ok && BrainText.Plain(said) is { Final: true } p) { if (working) { Goal!.Phase = Goal.Step.Held; waits = false; NightDesk.Shared.Ended(Goal.Id, false, Blinkline.Note.Parts(p.Text).Line); Keep(); } Fail(p.Text + (working ? "\nSay “go on” after that" : ""), false); return; }
        if (working) {
            var g = Goal!; Moved(); if (ok) g.Pauses = 0; bool needs = Goal.AsksYou(said) || Goal.Needs(said);
            if (ok && !needs && (g.Job.Done && !g.Job.Marks.Any(m => m.Skipped) || chat == null && g.Auto && g.Job.Marks.Count == 0 && (g.Idle > 0 || Blinkline.Job.Wonders(g.Ask)) && !Goal.Busy(said))) { DropGoal(g.Job.Done ? Blinkline.Over.Finished(true) : Blinkline.Over.Gone); Finish(said, mine); return; }
            // It waits for your answer, and you asked something back. You get that answer, and it goes on waiting for yours.
            if (ok && inquires && steps == 0 && !needs && (Was || Explains || Heard.Contains('?'))) { g.Phase = Goal.Step.Held; waits = true; Keep(); Finish(said, mine); asked = Now; return; }
            if (ok && !Explains && (own || Goal.Taste(said)) && g.Pushed < 2) { g.Tell("You asked the user to do or decide what you can do yourself: " + said); CarryOn(Why.Own, mine); return; }
            if (ok && needs) { g.Phase = Goal.Step.Held; waits = true; g.Tell("You asked the user: " + said); NightDesk.Shared.Asks(g.Id, said); Keep(); } else if (chat != null) { Awaits(chat, said, mine); return; } else { if (ok) g.Tell("You said: " + said); CarryOn(ok ? Why.Unfinished : Why.Broke, mine); return; }
        }
        if (chat != null && Goal == null && !Goal.AsksYou(said) && !Goal.Needs(said)) { if (Blinkline.Job.Leads(Heard)) { Fresh("the whole job they gave is done, and the other chat has nothing left open"); Awaits(chat, said, mine); return; } Watch.Shared.Add(new(chat.H, chat.App, "the answer", Now.AddHours(2)) { Reply = new(Now) }); }
        if (ok) Finish(said, mine); else Fail(BrainText.Plain(said)?.Text ?? said);
    }
    void Moved() { if (H.Screen != ended && did.Any(d => d.Length > 0)) Goal?.Gained(); ended = H.Screen; }
    /// The app itself waits for the answer of the other assistant.
    void Awaits(Win c, string said, int mine) { var g = Goal!; g.Tell("You said: " + said); g.Wait(c.App, "the answer", Answered.Then); coming++; Watch.Shared.Add(new(c.H, c.App, "the answer", Now.AddHours(4)) { Task = g.Id, Reply = new(Now, g.Peeks) }); did.Add("keeps an eye on " + c.App); Keep(); Finish(said, mine); }
    void Finish(string said, int mine) {
        if (turn != mine) return; if (Dry == null && steps > 0) Task.Run(() => { Thread.Sleep(60); H.Home(); }); First("answer"); asked = !softly && said.Contains('?') ? Now : null; var n = Blinkline.Note.Parts(said.Length == 0 ? "Done" : said); var (a, _) = Phrases.Split(said);
        if (!softly && tracing && trace.Count > 0 && asked == null && n.Facts.Length == 0 && said.Split(' ').Length < 7 && !Secret.Closed(H.Title)) Learn.Went(Heard, start, trace); if (mending) { Learn.Solved(string.Join(", ", did)); mending = false; }
        if (loose is { } s) { loose = asked == null ? null : loose; Memory.Close(s.goal.Id, asked == null ? Blinkline.Over.Gone : Blinkline.Over.Stuck("It asked you: " + said, false), Now); }
        Remember(steps == 0 ? Phrases.Whole(said) : Phrases.Split(said).Show); Line = n.Line; Facts = n.Facts; Set(Stage.Done); if (a.Length == 0 || !Speaks || softly) Voice.Chime(); else Voice.Say(a); Rest(1.5); if (brain is { Tired: true }) On.After(2, () => { if (!Busy) NewRules(); });
    }
    void Fail(string t, bool learn = true) { if (loose is { } s) { loose = null; Memory.Close(s.goal.Id, Blinkline.Over.Stuck(t, false), Now); } if (learn) Learn.Slipped("it couldn't do it", Heard, start, string.Join(", ", did), t); var n = Blinkline.Note.Parts(t.Length == 0 ? "That didn't work" : t); Line = n.Line; Facts = n.Facts; Set(Stage.Failed); Rest(3); }
    void Rest(double s) { int me = turn; On.After(s, () => { if (turn == me && State is Stage.Done or Stage.Failed && turn == me) { Heard = ""; Set(live ? Stage.Listening : Stage.Off); } }); }
    void Set(Stage s) {
        if (s != State) Note($"{s} step {steps}"); bool idle = !Busy; State = s; if (s != Stage.Thinking) hushed = false; bool busy = Busy; if (busy && idle && flows.Open) Last(); Escapes(); if (s is Stage.Off or Stage.Listening or Stage.Done or Stage.Failed) Finger.Shared.Hide(); var b = Bubble.Shared;
        if (s is Stage.Thinking or Stage.Acting) { int me = turn; var l = Line; if (s == Stage.Acting) b.Through(true); On.After(b.IsVisible ? 0 : .5, () => { if (turn == me && State is Stage.Thinking or Stage.Acting && answer == null && !hushed) b.Work(Line); }); }
        else if (s == Stage.Asking) { var say = live && !Risky ? $"Say “{(kind == Guard.Kind.Pay ? "yes, pay" : "yes")}”{(Always ? "" : ", “yes to all”")} or “no”" : ""; b.Ask(Line, string.Join("\n", new[] { Facts, tip, say }.Where(x => x.Length > 0)), yes, !Always && !mandates.Freed(alone)); } else if (s is Stage.Done or Stage.Failed) b.Say(Line, Facts, fails: s == Stage.Failed); else if (!b.Asking) { }
        if (!busy && flows.Now is { Sure: true }) Writes(""); else Notch.Shared?.Status(s switch { Stage.Off => Goal == null ? "" : Goal.Label.Upto(48), Stage.Listening => Heard.Length > 0 ? Heard.Suf(60) : "Listening", _ => hushed && Heard.Length > 0 ? Heard.Suf(60) : Line.Upto(48) }, s switch { Stage.Listening => Mood.Curious, Stage.Thinking or Stage.Acting => Mood.Focused, Stage.Asking => Mood.Alert, Stage.Done => Mood.Happy, Stage.Failed => Mood.Sleepy, _ => Mood.Idle }); Changed?.Invoke();
    }
    bool Explains => Rx.Hit(@"^(how|where|why|kaise)\b|^(show|teach|tell) me how\b|\bkaise\b|कैसे", Reflex.Tidy(Heard)); bool Was => Rx.Hit(@"^(did|has|have|is|are|was|were|does|what|which|who|when)\b|\b(gaya|gayi|hua|hui)( hai)?( kya)?$", Reflex.Tidy(Heard));

    /// Says something by itself, for example that a download has finished.
    public void Announce(string l, string f) { Note("announces"); if (answer == null) Bubble.Shared.Say(l, f); Voice.Chime(); if (Speaks && !talking && !Dictates) Voice.Say(l); }
    /// You said something while it was working.
    void CutIn(string t) {
        if (Numbers(t, true) || Backs(t)) return; var s = Phrases.Plain(t); if (s is "go on" or "continue" or "carry on" or "keep going" or "ok" or "okay") return; if (Phrases.Nudge(t) || Phrases.Same(t, Heard)) { Bubble.Shared.Say("Still on it", Line == "Thinking" ? "" : Line, true); return; }
        if (Permits(t, Now - yesAt < TimeSpan.FromSeconds(6)) && Leave.Only(Joined(t))) { mandates.Permit(Now); declined = false; Bubble.Shared.Say("OK, I won’t ask again", Leave.Promise, true); return; }
        if (s is "stop" or "stop it" or "stop that" or "cancel" or "cancel it" or "never mind" or "nevermind" or "leave it" or "ruko" or "ruk jao" or "bas" or "bas karo" or "band karo" or "रुको" or "बस") { Stop(); return; }
        if (Risky) return; if (Beside(t)) return; mandates.Hear(t, null, false, true, Goal != null, true); if (Goal?.Phase == Goal.Step.Held && waits) Goal.Phase = Goal.Step.Working; Goal?.Tell("The user said: " + t); cut = cut.Length > 0 ? cut : Heard; alone = false; declined = false; Drop(true); steps = 0; softly = false; okayed = null; tries.Clear(); trace.Clear(); tracing = false; Heard = t; Line = "Thinking"; Set(Stage.Thinking);
        _ = Send(t, turn, null, "(The user cut in while you were on the last request, so its last steps may be half done. If this corrects or adds to it, carry on from here with that in mind. If it is something new, do that instead. If it isn't meant for you, use no tools and answer only with a dash: your task then goes on.) ", true);
    }
    /// "Volume 30" or "remind me at five" while it works on something else: done at once, and the task goes on.
    bool Beside(string t) {
        if (Promise(t) is { } r) { aside.Add(t); Bubble.Shared.Say(r.line, r.facts, true); return true; } var l = Reflex.All(t, Around); if (!Reflex.Beside(l)) return false;
        aside.Add(t); Note("on the side"); _ = On.Back(() => { var say = ""; foreach (var m in l!) { var (ok, s) = Doing(m); say = ok ? m.Answer ? m.Say : s.Length > 0 ? s : m.Say : s; } Kit.Ui(() => { if (Busy && answer == null) Bubble.Shared.Say(say, "", true); if (l![^1].Answer && Speaks) Voice.Say(say); }); return 0; }); return true;
    }
    void Drop(bool ends = false) { spared = ends ? turn : -1; turn++; if (answer is { } a) { answer = null; a.TrySetResult(false); } Forget(); Ends(); brain?.Interrupt(); }
    /// Escape, the Stop button, or turning it off. Nothing more is clicked after this. keep: a new request takes its place, so an open task stays open.
    public void Stop(bool keep = false) {
        alone = false; if (!keep) { NoNumbers(); mandates.Stop(); cut = ""; if (Goal != null) DropGoal(Blinkline.Over.Left); if (loose is { } s) { loose = null; Memory.Close(s.goal.Id, Blinkline.Over.Left, Now); } } if (Busy && steps > 0) Learn.Slipped("stopped by the user", Heard, start, string.Join(", ", did));
        bool was = Busy; Drop(); Voice.Hush(); asked = null; if (!keep && was) { Line = "Stopped"; Facts = ""; Remember("Stopped"); Set(Stage.Done); Rest(1); }
    }

    // MARK: a task that goes on by itself, see Goal

    void Keep() { if (Goal != null) Memory.Keep(Goal.Keeps(), Now); Changed?.Invoke(); }
    /// What a longer task is about. After a question of its own, "the second one" alone would say nothing.
    string Whole => trail.LastOrDefault() is { } l && l.Said.Contains('?') && Now - l.At < TimeSpan.FromMinutes(5) && Heard.Split(' ').Length < 12 ? $"{l.Asked} (asked “{l.Said.Pre(120)}”, they said: {Heard})" : Heard;
    string Spoken => Goal?.Old == true ? alone ? "" : Heard : Heard + "\n" + (Goal?.Ask ?? "");
    /// A new task, with what the last one like it left behind. The words are for Claude.
    string Fresh(string until) { mandates.Begin(); var g = new Goal(Whole, until); if (loose is { } s) { g.Log = s.goal.Log; Memory.Close(s.goal.Id, Blinkline.Over.Gone, Now); loose = null; } var (log, hint) = Memory.Start(g.Id, g.Ask, g.Log, Now); g.Log = log; Goal = g; Keep(); return (g.Log.Text.Length == 0 ? "" : "\n" + g.Log.Text) + hint; }
    /// A request that needs many steps is kept open until it is really finished, also when Claude didn't think of that.
    void Lengthy() { if (Goal != null || over == turn || alone || declined || Explains || planning && final || !(Blinkline.Job.Long(Heard) || Blinkline.Job.Leads(Heard) || did.Count(d => d.Length > 0) >= 10)) return; Fresh("what they asked for is done, and the screen shows it"); Goal!.Auto = true; Note("this is a longer job"); }
    void Noted(Action<Log> f) { if (Goal?.Phase == Goal.Step.Working) { f(Goal.Log); Keep(); return; } if (Goal != null || Dry != null) return; var g = loose is { } l && l.heard == Heard ? l.goal : new Goal(Whole, "what they asked for is done"); f(g.Log); loose = (Heard, g); if (g.Log.Steps.Count > 2 || g.Log.About.Length > 0) Memory.Keep(g.Keeps(), Now); }
    void DropGoal(Over how) {
        mandates.End(); coming++; over = turn; waits = false; if (Goal is not { } g) return; NightDesk.Shared.Ended(g.Id, how.What == Blinkline.Over.Kind.Finished, how.What == Blinkline.Over.Kind.Stuck ? how.Why : how.What == Blinkline.Over.Kind.Finished ? "" : "You stopped it", how.Sure); Goal = null; Memory.Close(g.Id, how, Now); Watch.Shared.Drop(g.Id); Changed?.Invoke();
    }
    public void EndGoal(string say, string w = "", bool limit = false) { if (Goal is not { } g) return; DropGoal(w.Length == 0 ? Blinkline.Over.Gone : Blinkline.Over.Stuck(w, limit)); mandates.Stop(); Drop(); alone = false; Line = say; Facts = string.Join("\n", new[] { w, g.Story.LastOrDefault() ?? "" }.Where(x => x.Length > 0).Select(x => x.Pre(120))); Remember(say + ". " + Facts); Set(w.Length == 0 ? Stage.Done : Stage.Failed); if (Speaks) Voice.Say(say); Rest(3); }
    public void Resume() { if (Goal?.Phase == Goal.Step.Held) CarryOn(Why.Asked); }
    /// A job at a set time begins. The words were theirs when they gave it, so nothing is allowed now that they don't name.
    public void Job(Night n) {
        if (Goal != null || Busy || !Ready) { NightDesk.Shared.Ended(n.Id, false, "Another task was open"); return; } var z = TimeZoneInfo.Local; var g = new Goal(n.Ask, "what they asked for is done, and the screen shows it", Now, n.Id) { Phone = n.Phone }; g.Wait("the clock", "the time they set", n.Then(z)); Goal = g; mandates.Forget(); mandates.Hear(n.Free(z), null, n.Phone); mandates.Begin();
        if (mandates.Now is { Latest: true } m) Task.Run(() => { var l = FileDesk.Newest(m.Ends, m.Ask); Kit.Ui(() => { if (Goal?.Id == n.Id) mandates.Look([], null, l); }); }); Keep(); CarryOn(Why.Came);
    }
    void Over(Watch.Wait w, Why y) { if (w.Task is { } id) { if (Goal?.Id == id && Goal.Phase == Goal.Step.Waiting) { Note("the wait is over: " + y); CarryOn(y); } return; } Announce(y == Why.Came ? w.Say == "the answer" ? "It answered" : w.Then.Length > 0 ? w.Then : "It's ready" : y == Why.Hitch ? "Something went wrong" : "It didn't come", w.App); }
    /// Goes on with the open task as soon as that is in nobody's way: not while you talk, type or use the mouse, and not on a locked PC. mine: it is still its own turn.
    async void CarryOn(Why y, int? mine = null) {
        if (Goal is not { } g) return; int me = ++coming; bool told = false; await Task.Delay(y == Why.Broke ? 4000 : y == Why.Aside ? 3000 : 200);
        while (true) {
            if (me != coming || Goal?.Id != g.Id) return; if (!Ready) { EndGoal("I stopped here", "Blinky is off or not ready"); return; } if (y != Why.Asked && g.Over(Now)) { EndGoal("I stopped here", $"It took over {(int)Goal.Hours} hours"); return; }
            if (y == Why.Back && g.Rest is { } r && (r.Until > Now || r.Net && !NightDesk.Online)) { await Task.Delay(5000); continue; } bool ours = mine != null && mine == turn, free = answer == null && !talking && !Dictates && (ours || !Busy && Heard.Length == 0 | State != Stage.Listening);
            if (free && (y == Why.Asked || Dry != null || AgendaDesk.Still > 4 && !AgendaDesk.Locked || ours && AgendaDesk.Still > 1)) break; if (free && !ours && y == Why.Came && !told && !AgendaDesk.Locked) { told = true; Announce("It's there", "I go on when you pause"); } await Task.Delay(700);
        }
        var n = g.Go(y, Now); Keep(); if (!n.Goes) { EndGoal("I stopped here", n.Text, true); return; }
        NightDesk.Shared.GoesOn(g.Id); Note($"goes on by itself: {y}, round {g.Rounds}"); turn++; Heard = g.Ask; steps = idled = 0; if (y is Why.Back or Why.Asked or Why.Aside) tries.Clear(); okayed = null; did = []; lastTyped = ""; trace.Clear(); tracing = softly = mending = again = waits = declined = inquires = false; asked = null; cut = ""; alone = true;
        Bubble.Shared.Away(); Line = "Carrying on"; Set(Stage.Thinking); await Send(n.Text, turn, null, same: true, sure: true);
    }
}
