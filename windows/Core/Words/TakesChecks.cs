// TakesChecks: what the dictation key does to the microphone, and that every sentence stays with the press it was said in. SelfTest finds it by its name.
namespace Blinkline;

public static class TakesChecks {
    public static void Run(Action<string, bool> check) {
        void c(string n, bool ok) => check("dictation key: " + n, ok);
        {          // hold, speak, let go
            var k = new Takes(); var t = k.Press(7, 10)!; c("a key that is only just down is no dictation yet", k.Now == t && k.Held && !k.Any); c("held for a moment it is", k.Settles(t) && k.Any); c("letting go counts", k.Release(12, true) == Takes.Let.Finish);
            var s = k.Ends(9, true); c("the words belong to the window it began in", s?.To == 7 && k.Now == null && !k.Held && k.Waits(t) && k.Any); c("they are wanted", k.Came(s!) && !k.Waits(t) && k.Any); k.Typed(s!); c("then it is over", !k.Any && k.Ends(9) == null);
        }
        {          // Ctrl+C
            var k = new Takes(); var t = k.Press(7, 10)!; c("a shortcut gives the microphone back", k.Release(10.2, false) == Takes.Let.Off && t.Off && k.Now == null && !k.Any); c("and never counts as held for a moment", !k.Settles(t) && !k.Any); c("letting go twice does nothing", k.Release(10.3, true) == Takes.Let.Nothing);
        }
        {          // a sentence is still being read when the key goes down again, in another window
            var k = new Takes(); k.Press(7, 10); k.Release(12, true); var a = k.Ends(7, true)!; k.Press(8, 13); c("the first sentence keeps its own window", a.To == 7 && k.Now!.To == 8); c("a shortcut doesn't call off what was said before it", k.Release(13.1, false) == Takes.Let.Off && k.Now == null && k.Any && k.Waits(a.Take) && k.Came(a));
        }
        {          // one tap, two taps
            var k = new Takes(); var t = k.Press(7, 10)!; c("a single tap waits for a second", k.Release(10.1, true) == Takes.Let.Wait && k.Now == t && !k.Any); c("and is over when none comes", k.Stop(t) && k.Now == null); k.Press(7, 20); k.Release(20.1, true); k.Press(7, 20.3); c("the second tap begins hands-free", k.Release(20.4, true) == Takes.Let.Open && k.Open && k.Any && !k.Held);
            var a = k.Ends(7)!; var b = k.Ends(8)!; c("each sentence goes where it was said", a.To == 7 && b.To == 8 && k.Open); c("a shortcut doesn't end it", k.Press(8, 30) == null && k.Release(30.1, false) == Takes.Let.Nothing && k.Open); c("a tap does", k.Press(8, 31) == null && !k.Held && k.Release(31.1, true) == Takes.Let.Finish);
            var z = k.Ends(9, true)!; c("the end may be answered first, and the words before it still belong to it", k.Came(z) && k.Waits(z.Take) && k.Came(a) && k.Came(b) && !k.Waits(z.Take) && z.To == 9); foreach (var s in new[] { a, b, z }) k.Typed(s); c("nothing is left over", !k.Any);
        }
        { var k = new Takes(); k.Press(7, 1); k.Release(1.1, true); k.Press(7, 2); c("two slow taps are two single ones", k.Release(2.1, true) == Takes.Let.Wait); }
        {          // Escape
            var k = new Takes(); k.Press(7, 10); k.Release(12, true); var s = k.Ends(7, true)!; c("called off after letting go: the microphone was free already", !k.Stop() && !k.Any); c("and the words are thrown away", !k.Came(s) && !k.Any); k.Press(7, 20); c("called off while it is held", k.Stop() && k.Release(22, true) == Takes.Let.Nothing && k.Ends(7) == null);
        }
    }
}
