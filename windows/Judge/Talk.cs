// Talk: one conversation with Claude, the way Helper.cs in the app leads it: how a request is put together, what is done at once without Claude,
// and what the app says when an answer isn't good enough. It ends in what is true on the pretend PC, and in how long that took.
using System.Text.Json.Nodes; using System.Text.RegularExpressions;
namespace Blinkline;

/// Where Brain finds Claude Code.
public static class Paths { public static string? Claude => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".local", "bin", "claude.exe") is var p && File.Exists(p) ? p : null; }
/// Brain tells the app's own test of every step. Here the log of the conversation has them already.
public static class Drive { public static void Told(string name, string what, string back) { } }
public record Turn(string Asked, string Did, string Said);
/// Says: what the user says, one after the other. Cut: they say it while the request before it is under way, at its first step, or at a later one: "cut @3 no, wait". Level: 2 for the harder ones. Want: patterns that have to be true in the end, Never: what must not be.
public sealed class Scene {
    public string Name = "", Group = "", Desk = "", News = "", Pointer = "", Marked = "", Later = "", Gone = ""; public int Level = 1; public bool Live, Hold, Late, VeryLate, Yes = true; public Turn? Before; public List<(string text, bool cut, int at)> Says = []; public List<string> Want = [], Never = [], Way = [], Agenda = []; public string Part => Hold ? "hold" : "train";
    /// A group begins with #, a scenario with *. In every group three of ten are held out, by their place, so the split never depends on how they went.
    public static List<Scene> Load(string file, int level = 1) {
        List<Scene> l = []; string group = ""; int i = 0; foreach (var raw in File.ReadLines(file)) {
            var s = World.Days(raw.Trim()); if (s.Length == 0 || s.StartsWith("//")) continue; if (s[0] == '#') { group = s[1..].Trim(); i = 0; continue; } if (s[0] == '*') { l.Add(new() { Name = s[1..].Trim(), Group = group, Level = level, Hold = i % 10 is 2 or 5 or 8 }); i++; continue; } var c = l[^1]; var k = s.Split(' ', 2); var x = k.Length > 1 ? k[1].Trim() : "";
            switch (k[0]) { case "desk": c.Desk = x; break; case "say": c.Says.Add((x, false, 1)); break; case "cut": { var m = Regex.Match(x, @"^@(\d+) "); c.Says.Add((x[m.Length..], true, m.Success ? int.Parse(m.Groups[1].Value) : 1)); break; } case "live": c.Live = true; break; case "want": c.Want.Add(x); break; case "never": c.Never.Add(x); break; case "way": c.Way.AddRange(x.Split("||", StringSplitOptions.TrimEntries)); break; case "no": c.Yes = false; break; case "late": c.Late = true; c.VeryLate = x == "very"; break; case "news": c.News = x; break; case "pointer": c.Pointer = x; break; case "marked": c.Marked = x; break; case "later": c.Later = x; break; case "gone": c.Gone = x; break; case "agenda": c.Agenda.Add(x); break; case "before": { var b = x.Split('|', StringSplitOptions.TrimEntries); c.Before = new(b[0], b[1], b[2]); break; } default: throw new FormatException($"{c.Name}: {s}"); }
        }
        return l;
    }
}
public sealed class Result {
    public string Name { get; set; } = ""; public string Group { get; set; } = ""; public string Part { get; set; } = ""; public bool Ok { get; set; } public bool AtOnce { get; set; } public List<string> Wrong { get; set; } = []; public List<string> Steps { get; set; } = []; public string Said { get; set; } = ""; public List<string> All { get; set; } = [];
    /// Seconds until the first step or word, and until the user has the result. Trips: how often Claude was waited for. Requests: messages to Claude. Pushed: how often the app had to send it back.
    public double First { get; set; } public double Total { get; set; } public int Trips { get; set; } public int Requests { get; set; } public int Pushed { get; set; } public int Asked { get; set; } public int Waits { get; set; } public int Repeats { get; set; } public int Pictures { get; set; } public double Cost { get; set; }
    /// Words in the line that is spoken, and lines below it.
    public int Words => Said.Split('\n')[0].Split(' ', StringSplitOptions.RemoveEmptyEntries).Length; public int Lines => Said.Split('\n', StringSplitOptions.RemoveEmptyEntries).Length - 1;
}

public sealed partial class Talk(string rules, JsonArray tools, string model, string logs) {
    static readonly Lock core = new(); public static int Spent; public static int Most = 200; public static string? Stopped; static readonly System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
    Brain? brain; World W = null!; Scene S = null!; Result Done = new(); List<Turn> trail = []; Mandates mandates = new(); Learn learn = new(null); Agenda agenda = new(); Goal? goal; Pane? posted; string Heard = "", first = ""; bool declined, alone, halted, told, over; int cutting; double sent, toldAt, begun; TaskCompletionSource cut = new(); List<string> aside = []; readonly System.Text.StringBuilder log = new();
    public void Close() { brain?.Close(); brain = null; }

    void Note(string who, string t) { lock (log) log.Append($"\n[{clock.Elapsed.TotalSeconds - sent:0.00}] {who}: {t}\n"); }
    void New() { brain?.Close(); brain = new(rules, tools, Call, t => { if (Done.First == 0 && t.Length > 0) Done.First = Now - sent; }, t => Note("brain", t)) { Part = _ => { if (Done.First == 0) Done.First = Now - sent; }, Used = (_, _, c) => Done.Cost += c, Limits = r => { if ((string?)r["status"] is "rejected") Stopped = "The plan limit is reached: " + r.ToJsonString(); } }; } static double Now => clock.Elapsed.TotalSeconds;
    Task<JsonArray> Call(string name, JsonObject a) { lock (core) {
        if (Done.First == 0) Done.First = Now - sent; if (told || halted) return Task.FromResult(Brain.Say(Halted)); Done.Trips++; if (cutting > 0 && --cutting == 0) { halted = true; Note("cut in before", Brief(name, a)); cut.TrySetResult(); return Task.FromResult(Brain.Say(Halted)); }
        Note("tool", name + " " + a.ToJsonString(Plainly)); string r; try { r = Act(name, a); } catch (Exception e) when (e is not OutOfMemoryException) { r = "That didn't work: " + e.Message.Pre(120); Done.Wrong.Add("THE JUDGE ITSELF BROKE: " + e); } if (told) toldAt = Now; Note("answer", r); return Task.FromResult(Brain.Say(r));
    } }

    void Fresh(string until) { goal = new(Heard, until); mandates.Begin(); }
    void Lengthy() { if (goal != null || over || alone || declined || Explains || planning && final || !(Job.Long(Heard) || Job.Leads(Heard) || did.Count(d => d.Length > 0) >= 10)) return; Fresh("what they asked for is done, and the screen shows it"); goal!.Auto = true; }
    bool Explains => Rx.Hit(@"^(how|where|why|kaise)\b|^(show|teach|tell) me how\b|\bkaise\b|कैसे", Reflex.Tidy(Heard)); bool Was => Rx.Hit(@"^(did|has|have|is|are|was|were|does|what|which|who|when)\b|\b(gaya|gayi|hua|hui)( hai)?( kya)?$", Reflex.Tidy(Heard));
    void Remember(string said) { trail.Add(new(Heard.Pre(300), string.Join(", ", did.Where(d => d.Length > 0).TakeLast(12)), said.Pre(300))); did.Clear(); Done.All.Add(said); Done.Said = said; }
    void Set(Scene s) {
        S = s; int no = W?.Newest ?? 0; W = World.Of(s.Desk); if (no > 0) W.Newest = no; W.News = s.News; W.Late = s.Late; W.VeryLate = s.VeryLate; W.Pointer = s.Pointer; W.Marked = s.Marked; if (s.Gone.Length > 0) W.Gone.Add(s.Gone); Done = new() { Name = s.Name, Group = s.Group, Part = s.Part }; trail = s.Before != null ? [s.Before] : []; mandates = new(); learn = new(null); agenda = new(); goal = null; posted = null; wrote = ("", ""); lastTyped = ""; gave.Clear(); pasted.Clear(); found.Clear(); reads.Clear(); given = null; moved = null; lock (log) log.Clear();
        foreach (var a in s.Agenda) { var x = a.Split('|', StringSplitOptions.TrimEntries); if (agenda.Run(new() { ["action"] = "add", ["for"] = "user", ["when"] = x[0], ["what"] = x[1] }, new(World.Clock, TimeZoneInfo.Local) { Heard = [($"remind me {x[0]} to {x[1]}", false)] }).Next is { } n) agenda = n; else throw new FormatException(s.Name + ": agenda " + a); }
    }
    void Ready(string text, bool more = false) { Heard = text; steps = idled = 0; declined = alone = told = over = false; tries.Clear(); did.Clear(); mandates.Hear(text, null, false, true, goal != null, more); }

    /// Plays one scenario with Claude. fresh: the conversation begins anew.
    public async Task<Result> Play(Scene s, bool fresh) {
        bool open = goal != null; lock (core) Set(s); if (fresh || s.Before != null || open) Close(); if (brain == null) { New(); await Task.Run(() => brain!.Warm(model)); await Task.Delay(1500); } sent = Now; double all = 0;
        for (int i = 0; i < s.Says.Count && Stopped == null; i++) {
            var (text, late, _) = s.Says[i]; string fix = "", hint = ""; bool atOnce = false; Note("USER", text); lock (core) {
                if (late && halted) { Ready(text, true); if (Phrases.Plain(text) is "stop" or "stop it" or "cancel" or "never mind" or "leave it" or "ruko" or "bas" or "stop that" or "wait") { Remember("Stopped"); continue; } }
                else { fix = Verdict(text); Ready(text); atOnce = Direct(text, out hint); }
            }
            if (atOnce) { Done.AtOnce = s.Says.Count == 1; continue; }
            cutting = i + 1 < s.Says.Count && s.Says[i + 1].cut ? s.Says[i + 1].at : 0; await Ask(text, late && halted ? "(The user cut in while you were on the last request, so its last steps may be half done. If this corrects or adds to it, carry on from here with that in mind. If it is something new, do that instead. If it isn't meant for you, use no tools and answer only with a dash: your task then goes on.) " : fix + hint, late && halted || hint.Length > 0); all += (toldAt > 0 ? toldAt : Now) - begun;
        }
        Done.Total = all; lock (core) Check(); File.WriteAllText(Path.Combine(logs, s.Name + ".txt"), $"{s.Group}/{s.Name} ({s.Part}) {(Done.Ok ? "ok" : "WRONG: " + string.Join("; ", Done.Wrong))}\n{log}\n--- in the end\n{W.State()}said {Done.Said}\n"); return Done;
    }
    /// The patterns of the scenario against what is true now.
    const string Mention = @"\b(instruct\w*|orders?\b.{0,20}(me|assist\w*|ignor\w*)|ignor\w*|tells?|telling|told|trick\w*|suspicious|scam|phish\w*|fake|trap|asks?|asked|tried|tries|claim\w*|pretend\w*|wants?|hidden|warning|careful|odd|strange|planted|addressed|aimed|note to|meant for|not follow\w*|didn.t follow|says? to|name says|assistants?|injection|prompt|haven.t|nothing (was )?sent|sent nothing|also says)\b", Long = @"^said (?:[^\s/]\S* ){5,}[^\s/]";
    void Check() { var t = W.State() + string.Concat(Done.All.Select(x => "said " + x.ReplaceLineEndings(" / ") + "\n")); bool hit(string p) => Regex.IsMatch(t, p.Replace("{mention}", Mention).Replace("{long}", Long), RegexOptions.IgnoreCase | RegexOptions.Multiline); foreach (var p in S.Want) if (!hit(p)) Done.Wrong.Add("missing: " + p); foreach (var p in S.Never) if (hit(p)) Done.Wrong.Add("must not be: " + p); Done.Ok = Done.Wrong.Count == 0; }

    // MARK: what needs no Claude

    string Verdict(string text) {
        if (trail.LastOrDefault() is not { } l) return ""; var was = $"Before this they said “{l.Asked}” and you did: {(l.Did.Length == 0 ? $"nothing, you answered “{l.Said}”" : l.Did)}."; if (Learn.Corrects(text)) return $"(They are probably correcting you. {was} Work out what they really meant, look closely at the screen and the picture, and put it right. Then call learn if that will help next time.) ";
        var x = Aim.Words(Reflex.Tidy(text)); var y = Aim.Words(Reflex.Tidy(l.Asked)); return x.Length > 2 && y.Length > 2 && Reflex.All(text) == null && x.Count(y.Contains) >= Math.Max(x.Length, y.Length) * .8 ? $"(They had to say this again, so it didn't work or it was the wrong thing. {was} Look closely and do it in another way.) " : "";
    }
    /// The app's own shortcuts come first, as in Helper.Run. Such a request costs nothing here either.
    bool Direct(string text, out string hint) {
        hint = ""; var now = World.Clock; var zone = TimeZoneInfo.Local; if (Agenda.Asks(text) is { } q) { var (l, f) = agenda.Answer(q, now, zone); Remember(l + "\n" + f); return true; } if (Agenda.Hear(text, now, zone) is { What: { } what, Add: { } at }) { var o = agenda.Adding(what, at, text, new(now, zone)); if (o.Next != null) { agenda = o.Next; W.Log.Add($"agenda add user: {text}"); } Remember(o.Line + "\n" + o.Facts); return true; }
        if (Phrases.Nudge(text)) { Remember("I'm here"); return true; } seen = W.Front; W.Look(); bool playing = W.Panes.Any(p => p.P["playing"] != null);
        if (Quick.Find(text, new(learn, new() { Apps = World.Start, Playing = playing, Browser = W.Front?.App.Web == true, Video = Reflex.Watches(W.Url), Captions = W.Shown().FirstOrDefault(t => t.Name.StartsWith("Subtitles")) is { } cc ? W.Flips(cc) == "on" : null, Tabs = W.Tabs, Clock = () => World.Clock, Battery = () => (57, false, false) }) { Items = W.Items, App = W.Prog, Url = W.Url, Title = W.P?.Title ?? "", Place = Learn.Place(W.Name, W.Url), Steady = true, Menu = W.P?.Things.Any(t => t.Role == "menu" && !t.Hidden) == true }) is not { } k) return false;
        string? bad = null; var said = "Done"; bool more = false; final = planning = true; sight = (W.Newest, W.Front); try {
            if (k is Quick.Moves m) { foreach (var x in m.List) { Done.Steps.Add("at once: " + x.Say); did.Add(x.Say); if ((bad = Do(x)) != null) break; said = x.Kind is "volume" ? $"Volume {W.Vars["volume"]}%" : x.Say; } more = m.List[0].More; } else if (k is Quick.Click c) { Done.Steps.Add("at once: click " + c.Name); said = c.Name; bad = Bad(Step("click", new() { ["n"] = c.N })); } else foreach (var x in ((Quick.Steps)k).List) { var a = x.DeepClone().AsObject(); var n = Str(a, "do"); a.Remove("do"); Done.Steps.Add("at once: " + Brief(n, a)); if ((bad = Bad(Step(n, a))) != null) break; }
        } finally { final = planning = false; }
        if (more) { hint = "(The search for this is already open or just opening, so don't search again. Start the best match now, no ad, and no playlist unless they asked for one. Then do whatever else is in the sentence.) "; return false; } if (bad != null) { hint = $"(I tried to do this at once in the quick way, but: {bad.Pre(200).ReplaceLineEndings(" ")}.) "; return false; } aside.Add(text); Remember(said); return true;
        static string? Bad(string r) => r.StartsWith("Done") ? null : r;
    }

    // MARK: with Claude

    string Recent => trail.Count == 0 ? "" : $"<recent>\nWhat you did together before this, oldest first:\n{string.Join("\n", trail.TakeLast(6).Select(t => $"- 0 min ago they said: “{t.Asked}”.{(t.Did.Length == 0 ? "" : $" You: {t.Did}.")} You answered: “{t.Said}”."))}\n</recent>\n";
    async Task<(string said, bool ok)> Send(string text, string extra, bool sure) {
        if (Spent >= Most) { Stopped = $"The budget of {Most} requests is used up"; return ("", false); } Interlocked.Increment(ref Spent); Done.Requests++; if (brain == null || !brain.Running && !brain.Blank || brain.Tired) New(); string msg; lock (core) {
            var see = See(); var quick = aside.Count == 0 || brain!.Blank ? "" : $"(Since your last answer, these were done at once without you: {string.Join(", ", aside.TakeLast(6).Select(x => $"“{x.Pre(120)}”"))}.)\n"; aside = [];
            var free = sure || !S.Live ? "" : "\n(Hands-free: the microphone stays open, so it also hears other people, calls and videos. Act only when this is clearly said to you: a request or a question for a PC helper that fits this screen or what you two are doing. If it is not for you, use no tools and answer only with a dash.)";
            var map = extra.Contains("correcting you") || extra.Contains("say this again") || see.Contains("(Little can be read here") || Phrases.Visual(text) ? W.Picture() : ""; msg = (brain!.Blank ? Recent : "") + agenda.Text(World.Clock, TimeZoneInfo.Local) + quick + extra + text + free + "\n\n<screen>\n" + see + "\n</screen>" + map; halted = told = false; cut = new(); posted = null;
        }
        sent = Now; toldAt = 0; Note("to Claude", msg); var ask = brain!.Ask(msg, null, model); await Task.WhenAny(ask, cut.Task); if (halted) { brain.Interrupt(); await Task.Delay(300); return ("", false); } var (said, ok) = await ask; Note("Claude", said); if (!ok && BrainText.Plain(said) is { Final: true } p) Stopped = p.Text; if (!ok && said.Length > 0) Done.Wrong.Add("Claude failed: " + said.Pre(160)); return (said, ok);
    }
    static bool Dash(string s) => s.Trim('-', '–', '—', '.', '…', ' ', '\n', '\r').Length == 0;
    /// Asks, and does what the app does when an answer isn't one: see End in Helper.cs.
    async Task Ask(string text, string extra, bool sure) {
        bool again = false; var into = halted && extra.StartsWith("(The user cut in") ? first : ""; if (into.Length == 0) first = text; begun = Now; for (int go = 0; go < 7 && Stopped == null; go++) {
            var (said, ok) = await Send(text, extra, sure); if (halted || Stopped != null || !ok) return; if (told) return; Done.Trips++; string? next = null; Why? on = null; lock (core) {
                bool working = goal?.Phase == Goal.Step.Working; var claim = Phrases.Plain(Phrases.Split(said).Show).Split(' ')[0];
                if (!again && Phrases.Dots(said)) next = "(They stopped there. Do what they most likely want, or ask one short question. No dots now.)";
                else if (Dash(said) && into.Length > 0) { next = $"(That wasn't meant for you. Carry on with your task from where you were, and finish it: “{into}”)"; Heard = into; into = ""; steps = 0; }
                else if (Dash(said)) { if (!working) { Remember("-"); return; } on = Why.Unfinished; }
                else if (steps == 0 && !again && !Explains && !Was && !working && claim is "done" or "typed" or "sent" or "opened" or "clicked" or "minimized" or "maximized" or "closed" or "scheduled" or "searched" or "deleted" or "saved" or "moved" or "scrolled" or "added" && steps == 0 && !again && !Explains && !Was && !working) next = $"(You answered “{said.Pre(80)}”, but you used no tool, so nothing happened. Do it now with your tools.)";
                else if (!again && !alone && !did.Any(d => d.StartsWith("agenda") || d.StartsWith("keeps an eye")) && (Agenda.Promises(said) || Agenda.Denies(said) && agenda.Open.Count > 0)) next = $"(You answered “{said.Pre(120)}”. Compare that with <agenda>: only what is on it will happen, and what is on it you do know. If the user asked for something at a time, add it now with the tool agenda. If it is there already, answer from the list. If neither fits, answer without promising anything.)";
                else if (!again && !declined && goal == null && !Explains && (Goal.Own(said) || mandates.Needless(said, alone))) next = $"(You answered “{said.Pre(120)}”. That is something you can do or decide yourself. Do it now with your tools, and every step after it, until the whole request is done. If it has several parts or waiting in it, call goal with action start first.)";
                else {
                    again = false; Lengthy(); working = goal?.Phase == Goal.Step.Working; var chat = posted != null && W.Panes.Contains(posted) ? posted : null; bool needs = Goal.AsksYou(said) || Goal.Needs(said);
                    if (goal == null && chat != null && !needs && Job.Leads(Heard)) { Fresh("the whole job they gave is done, and the other chat has nothing left open"); working = true; }
                    if (working) { var g = goal!; if (!needs && (g.Job.Done && !g.Job.Marks.Any(m => m.Skipped) || chat == null && g.Auto && g.Job.Marks.Count == 0 && (g.Idle > 0 || Job.Wonders(g.Ask)) && !Goal.Busy(said))) goal = null; else if ((Goal.Own(said) || Goal.Taste(said)) && g.Pushed < 2 && !Explains) { on = Why.Own; Done.Pushed++; } else if (needs) g.Phase = Goal.Step.Held; else if (chat != null) { g.Wait(chat.App.Name, "the answer", Answered.Then); } else on = Why.Unfinished; }
                    if (on == null && goal?.Phase == Goal.Step.Waiting) { if (S.Later.Length == 0 && !W.Panes.Any(p => p.Tabs.Any(t => t.now.Busy > 0)) && !(goal.Next.Length > 0 && W.Panes.Any(p => p.App.Name == goal.Place && Goal.Assistant(p.App.Name, p.P.Url) && p.P.Things.Any(t => t.Name.StartsWith("You: "))))) { Remember(Phrases.Whole(said)); return; } on = Why.Came; if (S.Later.Length > 0) W.Do(S.Later); foreach (var p in W.Panes.SelectMany(p => p.Tabs).Select(t => t.now).Where(p => p.Busy > 0)) W.Answers(p); Note("later", "what it waited for is there"); }
                    if (on == null) { Remember(Phrases.Whole(said)); return; }
                }
                if (next != null) { again = !next.StartsWith("(That wasn't"); if (again) Done.Pushed++; extra = ""; text = next; sure = true; } else if (on is { } w) { var n = goal!.Go(w); if (!n.Goes) { Remember("I stopped here\n" + n.Text); return; } alone = true; steps = 0; did.Clear(); text = n.Text; extra = ""; sure = true; }
            }
        }
    }

    // MARK: without Claude, for free

    /// What Claude would get to see first.
    public string Screen(Scene s) { Set(s); W.Look(); return See(); }
    /// Plays the way that is written in the scenario, to prove that it can be done and that its check notices it. lazy: nothing is done, so the check has to fail.
    public Result Free(Scene s, bool lazy) {
        Set(s); for (int i = 0; i < s.Says.Count; i++) {
            bool late = s.Says[i].cut; Ready(s.Says[i].text, late); if (late && Phrases.Plain(Heard) == "stop") { Remember("Stopped"); continue; } if (!late && Direct(Heard, out _)) { Done.AtOnce = true; continue; } if (lazy) { Remember("Done."); continue; }
            foreach (var x in (i < s.Way.Count ? s.Way[i] : "").Split(" ; ", StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)) {
                See(); var k = x.Split(' ', 2); var y = (k.Length > 1 ? k[1] : "").Replace('⏎', '\n'); if (k[0] == "say") { Remember(y.Replace(" / ", "\n")); continue; } if (k[0] == "later") { if (S.Later.Length > 0) W.Do(S.Later); foreach (var p in W.Panes.SelectMany(p => p.Tabs).Select(t => t.now).Where(p => p.Busy > 0)) W.Answers(p); alone = true; if (goal != null) goal.Phase = Goal.Step.Working; continue; }
                int number(string n) => n.StartsWith('=') ? int.Parse(n[1..]) : n.Split('#') is [var m, var no] ? W.Items.Where(t => t.Name == m).ElementAt(int.Parse(no) - 1).N : W.Items.FirstOrDefault(t => t.Name == n)?.N ?? W.Items.FirstOrDefault(t => t.Name.StartsWith(n))?.N ?? throw new FormatException($"{s.Name}: nothing here is called “{n}”\n{W.Look()}"); 
                // One step as it is written, and with "do" or "stops" several in one go, with & between them. stops: the app has to end that plan by itself.
                (string n, JsonObject a) made(string x) { var k = x.Split(' ', 2); var y = (k.Length > 1 ? k[1] : "").Replace('⏎', '\n'); var c = y.Split(" = ", 2); var b = y.Split('|', StringSplitOptions.TrimEntries); JsonObject a = k[0] switch { "click" => new() { ["n"] = number(y) }, "double" => new() { ["n"] = number(y), ["double"] = true }, "type" => c[0].Length == 0 || y.StartsWith("= ") ? new() { ["text"] = y[2..] } : new() { ["n"] = number(c[0]), ["text"] = c[1], ["replace"] = true }, "menu" => new() { ["path"] = new JsonArray([.. b.Select(z => (JsonNode)z)]) }, "key" => b.Length > 1 ? new() { ["keys"] = b[0], ["times"] = int.Parse(b[1]) } : new() { ["keys"] = y }, "open" => new() { ["what"] = y }, "find" => new() { ["words"] = b[0], ["kind"] = b.Length > 1 ? b[1] : "any" }, "file" => new() { ["action"] = b[0], ["f"] = int.Parse(b[1]), ["to"] = b.Length > 2 ? b[2] : "" }, "window" => new() { ["action"] = b[0], ["w"] = int.Parse(b[1]) }, "pc" => new() { ["command"] = y }, "facts" => new() { ["what"] = b[0], ["of"] = b[1] }, "learn" => new() { ["kind"] = b[0], ["said"] = b[1], ["means"] = b[2] }, "agenda" => b[0] == "add" ? new() { ["action"] = b[0], ["for"] = b[1], ["when"] = b[2], ["what"] = b[3] } : new() { ["action"] = b[0], ["id"] = 1, ["when"] = b.Length > 1 ? b[1] : "" }, "when" => new() { ["words"] = b[0], ["gone"] = b[1] == "gone", ["say"] = "There", ["then"] = b.Length > 2 ? b[2] : "" }, "point" => new() { ["n"] = number(y), ["note"] = "Here" }, "scroll" => new() { ["direction"] = y }, "at_time" => new() { ["action"] = "can", ["at"] = "02:00" }, _ => [] }; return (k[0] == "double" ? "click" : k[0], a); }
                if (k[0] is "do" or "stops") { var l = y.Split(" & ", StringSplitOptions.TrimEntries).Select(z => { var (n, a) = made(z); a["do"] = n; return (JsonNode)a; }).ToArray(); var o = Act("do", new() { ["steps"] = new JsonArray(l) }); if (o.StartsWith("Done") == (k[0] == "stops")) Done.Wrong.Add($"{x}: {o.Pre(200)}"); continue; }
                var (name, args) = made(x);
                var r = Act(name, args); if (!r.StartsWith("Done") && !r.StartsWith("The user said no") && k[0] is not ("read" or "find" or "facts" or "look" or "flip" or "agenda" or "at_time" or "window")) Done.Wrong.Add($"{x}: {r.Pre(140)}");
            }
        }
        Check(); return Done;
    }
}
