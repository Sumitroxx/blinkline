// Dictation anywhere: hold its key, speak, let go, and the words stand where the cursor is. It never asks Claude, so nothing leaves the PC and nothing waits.
// A double tap keeps it open for longer texts: every sentence is typed when it is finished, until the next tap or Escape.
using System.Windows;
namespace Blinkline;

public sealed partial class Helper {
    bool flowing, flowOpen; int flowDue; DateTime flowAt, flowTap; nint flowTo; (nint h, string t, DateTime at) flowed;
    /// Words typed by dictation since the start, for the page.
    public int Dictated { get; private set; }
    void Flows() { var s = Senses.Shared; s.FlowKey = FlowKey; s.FlowDown += () => Kit.Ui(FlowDown); s.FlowUp += ok => Kit.Ui(() => FlowUp(ok)); }
    bool Dictates => flowing || flowOpen || flowDue > 0;
    async void FlowDown() {
        if (flowOpen || !Enabled || talking || Busy) { flowAt = default; return; }          // two hands on one keyboard would only get in each other's way
        flowAt = DateTime.Now; flowing = true; flowTo = Hands.Front; Voice.Hush(); if (!Ear.Ready) { flowing = false; Notch.Shared?.Open("Blinky", true); return; }
        if (Ear.Shared.Open) Ear.Shared.Anew(); else if (await Ear.Shared.Start() is { } bad) { flowing = false; var n = Blinkline.Note.Parts(bad); Bubble.Shared.Say(n.Line, n.Facts); return; }
        Senses.Shared.OwnEscape = true; if (flowing && (DateTime.Now - flowAt).TotalMilliseconds > 250 || flowOpen) Writes(""); else On.After(.25, () => { if (flowing) Writes(""); });
    }
    void FlowUp(bool ok) {
        bool tap = (DateTime.Now - flowAt).TotalMilliseconds < 300; if (flowOpen) { flowOpen = false; Last(); return; } if (!flowing) return; flowing = false;
        if (!ok) { FlowOff(); return; }          // it was part of a shortcut such as Ctrl+C
        if (tap) { if ((DateTime.Now - flowTap).TotalMilliseconds < 600) { flowOpen = true; flowTap = default; Ear.Shared.Anew(); Writes(""); } else { flowTap = DateTime.Now; On.After(.7, () => { if (!flowing && !flowOpen && flowDue == 0) FlowOff(); }); } return; }
        Last();
    }
    /// What was being said until now still counts.
    void Last() { flowDue++; Ear.Shared.Finish(); int due = flowDue; On.After(40, () => { if (flowDue >= due && !flowing && !flowOpen) FlowOff(); }); }          // the first time a graphics card needs a while, and no word may get lost over that
    /// Ends it. What was already typed stays.
    void FlowOff() { if (!Dictates && flowTap == default) return; flowing = flowOpen = false; flowDue = 0; flowTap = default; if (!live && !talking) Ear.Shared.Stop(); else Ear.Shared.Anew(); Senses.Shared.OwnEscape = Busy || live || talking; Notch.Shared?.Status(live ? "Listening" : "", live ? Mood.Curious : Mood.Idle); Changed?.Invoke(); }
    static void Writes(string t) => Notch.Shared?.Status(t.Length == 0 ? "Dictating" : t.Suf(60), Mood.Focused);
    bool Flows(string t) { if (!Dictates) return false; if (t.Length > 0) Writes(t); return true; }
    /// A finished sentence. True: it was dictation, so nobody else gets it.
    bool Flowed(string t) {
        if (!Dictates) return false; if (flowDue > 0) flowDue--; t = Learn.Right(t).Trim(); _ = FlowTypes(t); if (!Dictates) { if (!live && !talking) Ear.Shared.Stop(); Senses.Shared.OwnEscape = Busy || live || talking; } return true;
    }
    readonly SemaphoreSlim flowLane = new(1, 1);
    static void Copies(string t) {
#if DEBUG
        if (Ear.Closed) return;          // a test leaves your clipboard alone
#endif
        Clipboard.SetText(t);
    }
    async Task FlowTypes(string said) {
        void rest() { if (!Dictates) Notch.Shared?.Status(live ? "Listening" : "", live ? Mood.Curious : Mood.Idle); }
        if (said.Length == 0) { rest(); return; } await flowLane.WaitAsync(); try {
            if (Dictation.Scraps(said)) { var back = flowed; bool gone = DateTime.Now - back.at < TimeSpan.FromMinutes(3) && await On.Back(() => Unwrite(back.h, back.t)); if (gone) { flowed = default; Note("dictation taken back"); } else Bubble.Shared.Say("Nothing to take back", ""); rest(); return; }
            string typed = ""; var bad = await On.Back(() => {
                var h = Hands.Front; if (h == 0 || flowTo != 0 && !flowOpen && h != flowTo) return "The window changed"; var prog = Native.Behind(h); var title = Native.Title(h); if (Guard.Enter(prog, title) is Guard.Say.Never) return "Not in this window";
                var f = H.Focused; if (f.secure) return "Not in a password field"; if (H.Editable == false) return "No text field is active"; bool shell = Guard.Shell(prog, f.name); var where = Dictation.For(f.role, f.name, shell, false); var app = Desk.AppName(Native.Pid(h), h);
                if (Dictation.Text(said, H.Before, where, Learn.Names) is not { } w) return ""; if (Guard.Type(w, f, app, prog) != Guard.Say.Fine) return "That field needs your own hands";
                Watch.Shared.Mine(); var r = H.Write(w, true);          // a new line is Shift Enter everywhere, so dictation can never send anything
                if (r == Wrote.Moved) return "You went somewhere else"; if (r == Wrote.No) return "The text did not arrive"; typed = w; return null;
            });
            if (bad == null) { Dictated += Dictation.Count(typed); flowed = (Hands.Front, typed, DateTime.Now); Note($"dictated {Dictation.Count(typed)} words"); }
            else if (bad.Length > 0) { Note("dictation: " + bad); try { Copies(Dictation.Text(said, "", Dictation.Place.Text, Learn.Names) ?? said); Bubble.Shared.Say(bad, "Your words are copied. Paste them where you want them"); } catch { Bubble.Shared.Say(bad, ""); } }
            rest();
        } finally { flowLane.Release(); }
    }
#if DEBUG
    internal void Test(bool down, bool ok) { if (down) FlowDown(); else FlowUp(ok); } internal bool Typing => Dictates || flowLane.CurrentCount == 0;
#endif
    /// Takes the last dictated words out again, only when they still stand right before the cursor.
    static bool Unwrite(nint h, string t) { if (h == 0 || Hands.Front != h || t.Length is 0 or > 3000 || !H.Ends(t)) return false; Watch.Shared.Mine(); for (int i = 0, n = new System.Globalization.StringInfo(t.Replace("\r", "")).LengthInTextElements; i < n; i++) { if (Hands.Front != h) return false; Native.Press(new("delete", false, false, false, false)); if (i % 8 == 0) Thread.Sleep(4); } return true; }
}
