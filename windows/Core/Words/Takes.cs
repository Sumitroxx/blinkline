// Takes: the key for dictation, without the key. What holding it, tapping it twice, a shortcut such as Ctrl+C and another key mean for the microphone, and to which press each sentence belongs.
// The words come a moment after they were said. By then the key may be down again, the talk key may be, or another window may be in front. So a sentence keeps the press it was said in, and nobody else gets it.
namespace Blinkline;

public sealed class Takes {
    /// One press of the key, or one time of hands-free. To: the window that was in front when it began.
    public sealed class Take(nint to) {
        public nint To => to;
        /// Hands-free: it goes on until the next tap.
        public bool Open { get; internal set; }
        /// Called off. What still comes of it is thrown away.
        public bool Off { get; internal set; }
        /// It is dictation for certain, and no longer perhaps the beginning of a shortcut or a single tap.
        public bool Sure { get; internal set; }
        internal int Ears, Hands;          // how many sentences are still being read, and how many are being typed
    }
    /// A sentence on its way: whose it is, and the window it was said for.
    public sealed record Said(Take Take, nint To);
    /// What letting go of the key means. Off: it was a shortcut, and nothing is typed. Wait: a single tap, perhaps the first of two. Finish: what was said counts.
    public enum Let { Nothing, Off, Wait, Open, Finish }
    /// In seconds: a tap is shorter than this, and two of them follow each other faster than that.
    public const double Short = .3, Twice = .6;
    readonly Lock gate = new(); readonly List<Take> all = []; Take? now; bool down; double since, tapped = double.NegativeInfinity;

    /// The one that has the microphone.
    public Take? Now { get { lock (gate) return now; } }
    public bool Open => Now is { Open: true };
    /// The key is down, and it isn't about to end hands-free.
    public bool Held { get { lock (gate) return down && now is { Open: false }; } }
    /// Dictation is going on, from the first sound to the last letter. A key that is only just down doesn't count yet.
    public bool Any { get { lock (gate) return now is { Sure: true } || all.Any(t => !t.Off && (t.Ears > 0 || t.Hands > 0)); } }

    /// The key goes down. Null: hands-free is on, and this is the tap that ends it.
    public Take? Press(nint to, double at) { lock (gate) {
        down = true; since = at; if (now is { Open: true }) return null; if (now != null) now.Off = true; all.RemoveAll(t => t.Off || t.Ears == 0 && t.Hands == 0); all.Add(now = new(to)); return now;
    } }
    /// It was held for a moment and nothing else was pressed, so it is meant. False: it has ended meanwhile.
    public bool Settles(Take t) { lock (gate) { if (now != t || !t.Open && !down) return false; t.Sure = true; return true; } }
    /// The key is let go. alone: nothing else was pressed with it.
    public Let Release(double at, bool alone) { lock (gate) {
        if (!down) return Let.Nothing; down = false; if (now is not { } t) return Let.Nothing;
        if (!alone) { if (t.Open) return Let.Nothing; t.Off = true; now = null; return Let.Off; }          // Ctrl+C with the hands doesn't end hands-free
        if (t.Open || at - since >= Short) { t.Sure = true; return Let.Finish; } if (at - tapped < Twice) { tapped = double.NegativeInfinity; t.Open = t.Sure = true; return Let.Open; } tapped = at; return Let.Wait;
    } }
    /// A sentence ends here, and its words come later. front: the window in front now, for hands-free. last: it was the last one of this press. Null: nobody dictates, so it is for Blinky.
    public Said? Ends(nint front, bool last = false) { lock (gate) { if (now is not { } t) return null; t.Ears++; if (last) now = null; return new(t, t.Open ? front : t.To); } }
    /// Its words are here. False: it was called off, so nobody wants them.
    public bool Came(Said s) { lock (gate) { s.Take.Ears--; if (s.Take.Off) return false; s.Take.Hands++; return true; } }
    /// They are typed, or it couldn't be done.
    public void Typed(Said s) { lock (gate) s.Take.Hands--; }
    /// Are words of this one still being read?
    public bool Waits(Take t) { lock (gate) return !t.Off && t.Ears > 0; }
    /// Calls off this one, or all of them. True: it had the microphone.
    public bool Stop(Take? one = null) { lock (gate) { bool had = now != null && (one == null || one == now); if (one != null) one.Off = true; else foreach (var t in all) t.Off = true; if (had) now = null; return had; } }
}
