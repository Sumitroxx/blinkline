// Dictation anywhere: hold its key, speak, let go, and the words stand where the cursor is. It never asks Claude, so nothing leaves the PC and nothing waits.
// A double tap keeps it open for longer texts: every sentence is typed when it is finished, until the next tap or Escape. What a press means is decided in Takes.
using System.Windows;
namespace Blinkline;

public sealed partial class Helper {
    readonly Takes flows = new(); string? flowLack; double flowAt; (nint h, string t, DateTime at) flowed; static double Clock => Environment.TickCount64 / 1000.0;
    /// Words typed by dictation since the start, for the page.
    public int Dictated { get; private set; }
    void Flows() { var s = Senses.Shared; s.FlowKey = FlowKey; s.FlowDown += () => Kit.Ui(FlowDown); s.FlowUp += ok => Kit.Ui(() => FlowUp(ok)); }
    bool Dictates => flows.Any;
    /// The window in front, 0 when it is one of ours. The microphone asks this, so it must not wait for the thread of the windows, which may be waiting for the microphone.
    static nint Ahead { get { var h = Native.GetForegroundWindow(); return Native.Pid(h) == self ? 0 : h; } }
    async void FlowDown() {
        if (!Enabled || talking || answer != null) return;          // while it works it listens too, so nothing that was said is lost. It is typed when the work is done, see FlowTypes: two hands on one keyboard would only get in each other's way
        Forget(); flowLack = null; flowAt = Clock; if (flows.Press(Hands.Front, flowAt) is not { } t) return; Voice.Hush(); On.After(.25, () => { if (flows.Settles(t)) { Escapes(); Writes(""); } });
        string? bad = ""; if (Ear.Ready) { bad = null; if (Ear.Shared.Open) Ear.Shared.Anew(); else bad = await Ear.Shared.Start(); }
        if (bad == null) MicOff();          // it was let go or called off while the microphone was still opening
        else if (flows.Now == t) { flowLack = bad; FlowOff(t); } else if (!t.Off) Lacks(bad);
    }
    void FlowUp(bool ok) {
        var how = flows.Release(Clock, ok); if (flowLack is { } bad) { flowLack = null; if (ok && Clock - flowAt >= Takes.Short) Lacks(bad); return; }          // a shortcut such as Ctrl+C needs no microphone, so it isn't told about one
        switch (how) {
            case Takes.Let.Off: FlowBack(); break; case Takes.Let.Finish: Last(); break; case Takes.Let.Open: Ear.Shared.Anew(); Escapes(); Writes(""); break;
            case Takes.Let.Wait: var t = flows.Now; On.After(.7, () => { if (t is { Open: false } && flows.Now == t) FlowOff(t); }); break;
        }
    }
    static void Lacks(string bad) { if (bad.Length == 0) { Notch.Shared?.Open("Blinky", true); return; } var n = Blinkline.Note.Parts(bad); Bubble.Shared.Say(n.Line, n.Facts); }
    /// What was being said until now still counts.
    void Last() { if (flows.Ends(Hands.Front, true) is not { } s) return; if (talking) { Flowed("", s); return; } Ear.Shared.Finish(s); MicOff(); On.After(40, () => { if (!flows.Waits(s.Take)) return; FlowOff(s.Take); FlowSays("I couldn’t read that in time", "Please say it again"); }); }          // the first time a graphics card needs a while, and no word may get lost over that
    /// Ends it, this one or all. What was already typed stays, and what still comes is thrown away.
    void FlowOff(Takes.Take? one = null) { if (flows.Stop(one)) FlowBack(); else { MicOff(); FlowRests(); } }
    /// The microphone goes back to whoever had it before.
    void FlowBack() { if (live || talking) Ear.Shared.Anew(); else MicOff(); FlowRests(); }
    void FlowRests() { if (!Dictates && State is Stage.Off or Stage.Listening) Set(State); else Escapes(); }
    static void Writes(string t) => Notch.Shared?.Status(t.Length == 0 ? "Dictating" : t.Suf(60), Mood.Focused);
    bool Flows(string t) { if (talking || flows.Now == null) return false; if (t.Length > 0) Writes(t); return true; }
    /// A finished sentence. True: it was dictation, so nobody else gets it.
    bool Flowed(string t, object? whose) { if (whose is not Takes.Said s) return false; bool wanted = flows.Came(s); MicOff(); if (wanted) { if (t.Length > 0) flowAt = Clock; _ = FlowTypes(t, s); } return true; }
    readonly SemaphoreSlim flowLane = new(1, 1);
    /// Never over a question that is open: its buttons have to stay.
    void FlowSays(string l, string f = "") { if (answer == null) Bubble.Shared.Say(l, f); }
    static void Copies(string t) {
#if DEBUG
        if (Ear.Closed) return;          // a test leaves your clipboard alone
#endif
        Clipboard.SetText(t);
    }
    async Task FlowTypes(string said, Takes.Said? s = null) {
        said = Learn.Right(said).Trim(); await flowLane.WaitAsync(); try {
            if (said.Length == 0) return;
            if (Dictation.Scraps(said)) { var back = flowed; bool gone = DateTime.Now - back.at < TimeSpan.FromMinutes(3) && await On.Back(() => Reins.Held(() => s?.Take.Off != true, () => Hands.LetGo(() => !Reins.Off) && !Busy && Unwrite(back))); if (gone) { flowed = default; Note("dictation taken back"); } else FlowSays("Nothing to take back"); return; }
            string typed = ""; nint at = 0; bool secret = false; string no(string why) { secret = true; return why; } var bad = await On.Back(() => Reins.Held(() => s?.Take.Off != true, () => {
                // First its own work has to be done, and then your keys and your mouse have to be at rest: you may be holding the key again for the next sentence. Only then is it looked where the words go, or they would land where you click next.
                bool off() => s?.Take.Off == true; for (int i = 0; Busy && answer == null && i < 300 && !off(); i++) Thread.Sleep(100); if (!Hands.LetGo(() => !off())) return off() ? "" : "A key was held down"; Hands.GiveWay(); if (off()) return ""; if (Busy) return "I was still at work"; long since = Environment.TickCount64;
                var h = at = Hands.Front; if (h == 0 || s is { To: not 0 } && h != s.To) return "The window changed"; var prog = Native.Behind(h); var title = Native.Title(h); if (Guard.Enter(prog, title) is Guard.Say.Never) return no("Not in this window");
                var f = H.Focused; if (f.secure) return no("Not in a password field"); if (H.Editable == false) return "No text field is active"; var field = H.HeldId; bool shell = Guard.Shell(prog, f.name); var where = Dictation.For(f.role, f.name, shell, H.OneLine); var app = Desk.AppName(Native.Pid(h), h);
                var fore = flowed.h == h && DateTime.Now - flowed.at < TimeSpan.FromSeconds(90) ? flowed.t : ""; if (Dictation.Text(said, H.Before, where, Learn.Names, fore) is not { } w) return ""; if (H.Caret is { after.Length: > 0 } k && char.IsLetterOrDigit(k.after[0]) && !char.IsWhiteSpace(w[^1])) w += " ";          // in the middle of a sentence, right before a word
                if (Guard.Type(w, f, app, prog) is var g && g != Guard.Say.Fine) return g is Guard.Say.Never ? no("That field needs your own hands") : "A new line could start something there";
                Watch.Shared.Mine(); var r = H.Write(w, true, (h, field, since));          // a new line is Shift Enter, and in a field with one line there is none, so dictation can never send anything
                if (r == Wrote.Moved) return off() ? "" : H.Stolen.Length > 0 ? "Something else took the cursor" : "You went somewhere else"; if (r == Wrote.No) return "The text did not arrive"; typed = w; return null;
            }));
            if (bad == null) { Dictated += Dictation.Count(typed); flowed = (at, typed, DateTime.Now); Note($"dictated {Dictation.Count(typed)} words"); }
            else if (bad.Length > 0) { Note("dictation: " + bad); var f = ""; if (!secret) try { Copies(Dictation.Text(said, "", Dictation.Place.Text, Learn.Names) ?? said); f = "Your words are copied. Paste them where you want them"; } catch { } FlowSays(bad, f); }          // what was said for a password field may be one, and the clipboard is open to every app
        } finally { flowLane.Release(); if (s != null) flows.Typed(s); FlowRests(); }
    }
#if DEBUG
    internal void Test(bool down, bool ok) { if (down) FlowDown(); else FlowUp(ok); } internal bool Typing => Dictates || flowLane.CurrentCount == 0;
#endif
    /// Takes the last dictated words out again, only when all of them still stand right before the cursor.
    static bool Unwrite((nint h, string t, DateTime at) was) {
        var (h, t, at) = was; Hands.GiveWay(); if (h == 0 || Hands.Front != h || t.Length is 0 or > 3000) return false; var rest = TimeSpan.FromMilliseconds(Environment.TickCount64 - Senses.Shared.UserAt) > DateTime.Now - at;          // some apps only give the whole text. When you touched nothing since, the cursor is still at its end
        var left = H.Left(t.Length + 8); int n = Dictation.Taken(left ?? (rest ? H.Held.Text : null) ?? "", t); if (n == 0) return false; Watch.Shared.Mine(); var field = H.HeldId; long since = Environment.TickCount64;
        // For a long text this takes a while. When you use the mouse or the keys meanwhile, the cursor may stand in your own words, so it goes on only while the rest of the dictated ones is still right before it.
        bool still(string rest) { Hands.GiveWay(); if (!Hands.LetGo(() => !Reins.Off) || Hands.Front != h || H.HeldId != field) return false; since = Environment.TickCount64; return Dictation.Taken(H.Left(rest.Length + 8) ?? "", rest) > 0; }
        bool back(int n) { for (int i = 0; i < n; i++) { if (Reins.Off || Hands.Front != h || Senses.Shared.UserAt >= since && !still(Dictation.Front(t, i))) return false; Native.Press(new("delete", false, false, false, false)); if (i % 8 == 0) Thread.Sleep(4); } return true; }
        if (!back(n) || left == null) return true; string? a = null, b = H.Left(t.Length + 8); for (int i = 0; i < 20 && a != b; i++) { Thread.Sleep(60); a = b; b = H.Left(t.Length + 8); } if (b != null) back(Dictation.Rest(left, b, t)); return true;          // first until it stands still, or it would press too often in a slow app
    }
}
