// Room: what the open microphone hears is weighed here first, see Meant. Talk in the room stays on this PC: nothing is sent, nothing pops up, and the log only learns that there was some.
// An open microphone that nobody uses closes by itself. And what the page Blinky needs to know about its settings and to do something again.
using System.Windows.Threading;
namespace Blinkline;

public sealed partial class Helper {
    /// near: when it last did or answered something. opened: when the microphone was left open. weighed: the last sentence that came here. held: it came while the talk key was still down. doubt: what it thinks about right now may be talk.
    DateTimeOffset near, opened, weighed; bool held, doubt, wasLive; DispatcherTimer? watch;
    /// Off: every sentence goes to Claude, which decides, as it was before.
    public static bool Filters { get => Prefs.Bool("roomFilter", true); set => Prefs.Set("roomFilter", value); }
    /// The key for dictation, 0 when it is off. One key can't do both, and then the talk key comes first.
    public static int FlowKey => (int)Prefs.Num("flowKey", 163) is var k && k == (int)Prefs.Num("talkKey", 165) ? 0 : k;

    void Rooms() { Changed += Follow; watch = new(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(10) }; watch.Tick += (_, _) => Unused(); watch.Start(); Task.Run(() => Meant.For("she had no lunch with us yesterday", new())); }          // building the patterns takes a tenth of a second, so it is done before the first sentence
    /// Whatever it did or said shows that you two are talking. A dash of Claude leads straight back to Listening, so it doesn't count.
    void Follow() { Watch.Shared.Eyes(live || State != Stage.Off); if (live != wasLive) { wasLive = live; if (live) opened = Now; } if (State is Stage.Acting or Stage.Asking or Stage.Done or Stage.Failed) near = Now; if (State != Stage.Thinking) doubt = false; }

    /// True: this was talk in the room, and it ends here. Called before a sentence is taken as a request or as a word in between.
    bool Stays(string t) {
        var before = weighed; bool key = talking || held || downAt > opened && downAt > before && Now - downAt < TimeSpan.FromSeconds(40); weighed = Now; held = talking;
        if (!live || !Filters || key) { doubt = false; return false; }          // with the talk key held, all of it is meant. The press that opened the microphone doesn't count
        // A task that waits by itself for hours is no reason to pass on all that is said meanwhile. One that works, or that asked you something, is.
        bool open = Busy && !doubt || asked is { } a && Now - a < TimeSpan.FromSeconds(waits ? 300 : 40) || Goal?.Phase == Goal.Step.Working; var v = Meant.For(t, Air(open));
        if (v != Meant.Say.No) { doubt = v == Meant.Say.Ask; return false; }
        Unmeant(t); passed = t; passedAt = Now; Note("stayed on the PC"); if (!Busy) { Heard = ""; Line = "Listening"; Set(Stage.Listening); } return true;
    }
    /// What is known right now about whom you may be talking to. open: a word may belong to something that is going on.
    Meant.Context Air(bool open) {
        var w = Around; bool known(string x) => Learn.Taught(x) != null || AgendaDesk.Shared.Knows(x) || Memory.Asks(x) || Leave.Only(x) || Goal != null && Goal.Word(x) != null || Quick.Find(x, new(Learn, w) { Items = H.Items, App = H.Bundle, Url = H.Url, Title = H.Title, Place = Venue, Steady = true }) != null;
        return new() { Since = (Now - near).TotalSeconds, Open = open, Noise = Risky, Names = [.. Desk.All().Select(x => x.App), .. H.Names], World = w, Known = known, Passed = Now - passedAt < TimeSpan.FromSeconds(Meant.Near) ? passed : "" };
    }
    /// The same as after a dash of Claude, see End: an order in these words is forgotten, a no in them stays. While another sentence is still being thought about, its own yes must not get lost, so there only a no counts.
    void Unmeant(string t) { if (!Busy) { mandates.Hear(t, null, false, !Risky, Goal != null); mandates.Unheard(); } else if (Leave.Withdrawn(t)) mandates.Hear(t, null, false, false, Goal != null, true); }

    /// Ten minutes without a request, and the microphone closes. The same for hands-free dictation without a word. In openMinutes you choose another time, and 0 leaves it open.
    void Unused() {
        if (Senses.Shared.Lost) On.After(.2, Senses.Shared.Free); double m = Prefs.Num("openMinutes", 10); if (m <= 0 || Busy || talking || Bubble.Shared.IsVisible) return;
        if (flows.Open && Clock - flowAt > m * 60 && !(Ear.Shared.Talking && Clock - flowAt < m * 60 + 60)) { Note("dictation closes by itself"); FlowOff(); Bubble.Shared.Say("Dictation off", "Tap its key twice when you need it"); return; }
        if (!live || Dictates) return; var idle = Now - (near > opened ? near : opened);
        if (idle < TimeSpan.FromMinutes(m) || Ear.Shared.Talking && idle < TimeSpan.FromMinutes(m + 1)) return;          // you may be in the middle of a sentence
        Note("the microphone closes by itself"); Listen(false); Bubble.Shared.Say("Microphone off", "Tap the talk key when you need me");
    }

    /// The chip Again, next to something you asked for. Only your click leads here. Without the hint it would take this for a complaint about the last time.
    public void Again(string text) => _ = Run(text, hint: AgendaDesk.Shared.Knows(text) ? "" : "(They pressed Again next to this earlier request of theirs: they want the same once more. The last time was fine.) ");
}
