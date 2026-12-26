// Swap: changes some words in a text and leaves everything else letter for letter. Claude names the words and what takes their place, the app puts the text together.
// So a long text isn't written anew, and what is hidden from Claude in it stays as it is. Only text, no screen: the checks test all of it.
namespace Blinkline;

public static class Swap {
    /// "(hidden)" stands for a password or a number that Claude never saw. Typed back into a note, it would take the place of the real one.
    public static bool Hides(string t) => t.Contains(Secret.Mark, StringComparison.OrdinalIgnoreCase);
    public const string Hidden = "Nothing was typed: “(hidden)” stands for something that only the user can see, and typing it would write over the real one. Change only the words you mean, with instead.";
    static string Lines(string s) => Text.Ends(s).Replace('⏎', '\n');
    /// What was done, for the page and for what Claude hears about it later.
    public static string Told(string text, string instead) { static string q(string s, int n) => "“" + s.Trim().Pre(n).Replace('”', '"') + "”"; return instead.Length == 0 ? q(text, 260).Insert(0, "typed ") : text.Trim().Length == 0 ? "took out " + q(instead, 160) : $"typed {q(text, 200)} instead of {q(instead, 120)}"; }
    /// Only the words that really differ: from where in old and how many letters, and what takes their place. "at ten.⏎Bring a hat" → "at ten sharp.⏎Bring a hat" touches only "ten.", so the two paragraphs stay two.
    public static (int skip, int size, string put) Core(string old, string with) {
        string o = Lines(old), w = Lines(with); static bool part(char c) => !char.IsWhiteSpace(c); int a = 0, b = 0, m = Math.Min(o.Length, w.Length); while (a < m && o[a] == w[a]) a++; while (b < m - a && o[^(b + 1)] == w[^(b + 1)]) b++;
        while (a > 0 && part(o[a - 1]) && (a < o.Length && part(o[a]) || a < w.Length && part(w[a]) || o.Length - a - b == 0)) a--; while (b > 0 && part(o[^b]) && (b < o.Length && part(o[^(b + 1)]) || b < w.Length && part(w[^(b + 1)]))) b--;          // whole words
        if (o[a..^b].Trim().Length == 0) { while (a > 0 && !part(o[a - 1])) a--; while (a > 0 && part(o[a - 1])) a--; if (o[a..^b].Trim().Length == 0) { while (b > 0 && !part(o[^b])) b--; while (b > 0 && part(o[^b])) b--; } } return (a, o.Length - a - b, w[a..^b]);          // something only came in: the word next to it is written once more, because there is nothing to mark
    }
    /// May the whole text be written anew, because its words can't be marked? stood: what the change was worked out from. now: what the field says at the last moment, and once more when all of it is marked.
    /// Some editors only give the part that is on the screen, and Windows cuts what is very long. What isn't there would be lost.
    public static bool Whole(string stood, string? now) => now != null && stood.Length < 99_000 && Lines(stood) == Lines(now);
    /// text: what the field holds now. old: words that stand in it exactly once. Gives back the whole new text, or why it can't be done.
    public static (string? whole, string bad) Of(string? text, string old, string with) {
        if (Hides(old) || Hides(with)) return (null, Hidden); string t = Lines(text ?? ""), o = Lines(old); if (t.Trim().Length == 0) return (null, "This field doesn't tell what stands in it, so nothing was changed. Only when you can see all of it, type the whole text with replace: true.");
        int n = 0; for (int i = t.IndexOf(o, StringComparison.Ordinal); i >= 0; i = t.IndexOf(o, i + 1, StringComparison.Ordinal)) n++;
        if (n != 1) return (null, n == 0 ? $"Nothing was changed: “{old.Upto(80)}” doesn't stand there like this. Give the words exactly as they are in the field." : $"Nothing was changed: “{old.Upto(80)}” stands there {n} times. Give a few more of the words around it.");
        int at = t.IndexOf(o, StringComparison.Ordinal); var whole = t[..at] + Lines(with) + t[(at + o.Length)..]; return whole.Length == 0 ? (null, "That would leave nothing in the field. Use ctrl+a and delete for that.") : whole == t ? (null, "That is what stands there already.") : (whole, "");
    }
}
public static class SwapChecks {
    public static void Run(Action<string, bool> check) {
        const string note = "Guest wifi: Harbour-Guest\r\nPassword: tin-roof-88\r\nThe key is under the pot\r\nBins go out on Monday"; string done(string old, string with) => Swap.Of(note, old, with).whole ?? ""; string bad(string old, string with) => Swap.Of(note, old, with).bad;
        void core(string old, string with, string mark, string put) { var (a, n, w) = Swap.Core(old, with); check($"swap: “{mark}” becomes “{put}”" + (old.Substring(a, n) == mark && w == put ? "" : $", it was “{old.Substring(a, n)}” and “{w}”"), old.Substring(a, n) == mark && w == put && old[..a] + w + old[(a + n)..] == with); }
        core("Shopping for Monday", "Shopping for Sunday", "Monday", "Sunday"); core("at ten.\nBring a hat", "at ten sharp.\nBring a hat", "ten.", "ten sharp."); core("the red gate", "the gate", "red ", ""); core("bread", "rye bread", "bread", "rye bread"); core("a b c", "a b c d", "c", "c d"); core("hat", "cap", "hat", "cap"); core("milk\nCall Tomas", "milk, then call Tomas", "milk\nCall", "milk, then call"); core("one two", "", "one two", ""); core("x a", "y x a", "x", "y x"); core("on Monday", "Tuesday", "on Monday", "Tuesday"); core("\nBins go", "", "\nBins go", "");
        check("swap: what was done", Swap.Told("nine", "") == "typed “nine”" && Swap.Told("nine", "four") == "typed “nine” instead of “four”" && Swap.Told("", " The end.") == "took out “The end.”");
        check("swap: all of it only when all of it is known", Swap.Whole("a\r\nb", "a\rb") && !Swap.Whole("a b", "a b c") && !Swap.Whole("a", null) && !Swap.Whole(new string('a', 100_000), new string('a', 100_000)));
        check("swap: only these words", done("under the pot", "under the bench") == "Guest wifi: Harbour-Guest\nPassword: tin-roof-88\nThe key is under the bench\nBins go out on Monday");
        check("swap: over the end of a line, as Claude sees it", done("the pot⏎Bins", "the bench⏎The bins").Contains("the bench\nThe bins go out") && done("the pot\nBins", "the bench\nBins").Contains("the bench\nBins go")); check("swap: takes words out", done("\nBins go out on Monday", "").EndsWith("under the pot"));
        check("swap: spaces and mistakes stay", Swap.Of("a  b,  recieve. End", "End", "Ende").whole == "a  b,  recieve. Ende"); check("swap: lines that end like in Notepad", Swap.Of("milk\rbread\rrice", "bread", "rye bread").whole == "milk\nrye bread\nrice"); check("swap: exactly as it is written", bad("Under The Pot", "x").Contains("doesn't stand there")); check("swap: twice is not clear", bad("Guest", "x").Contains("2 times") && Swap.Of("aaa", "aa", "b").bad.Contains("2 times"));
        check("swap: what is hidden is never typed", Swap.Hides("Password: (hidden)") && bad("Password: (hidden)", "Password: x") == Swap.Hidden && bad("pot", "(hidden)") == Swap.Hidden && !Swap.Hides("a hidden door")); check("swap: an empty or silent field", Swap.Of(null, "a", "b").whole == null && Swap.Of(" ", "a", "b").whole == null && Swap.Of("a", "a", "").whole == null && Swap.Of("a", "a", "a").whole == null);
    }
}
