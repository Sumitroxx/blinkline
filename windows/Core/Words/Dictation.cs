// Dictation: what you say becomes text at the cursor, the way you would have typed it. No AI and no network, only these rules.
// They take out what nobody types, such as "um" or the same small word twice, and leave everything else exactly as it was said.
using System.Text.RegularExpressions;
namespace Blinkline;

public static class Dictation {
    /// What the place wants. Search: a field with one line, and there without a full stop. Raw: a terminal or code, where a capital or a full stop would be wrong, and a line end would run it.
    public enum Place { Text, Search, Raw }
    static string Swap(string s, string p, string w) => Rx.Swap(s, p, w, true);
    const string smalls = "the|a|an|to|of|in|on|at|is|are|was|and|or|but|i|we|you|he|she|it|they|my|your|our|for|with|this|if|so|will|be";
    /// A new line only when it was said as an order. "A new line of products" stays.
    const string layout = @"(?<!\b(?:a|the|this|that|our|my|your|their|his|her|its|another|every|each|one|some|any|whole|brand|first|second|last)\s)\b(?:new|next) (line|paragraph)\b(?!\s+(?:of|for|in|is|was|are|and|or|to|with|about|has|at|that|which|items?|manager|up)\b)";
    const string scrap = @"[,.;:!?\s]*(?:(?<!\b(?:to|i|you|we|they|he|she|will|can|could|would|should|must|not|don['’]t|never|let['’]s|i['’]ll|we['’]ll|did|didn['’]t|please)\s)\bscratch that\b(?!\s+(?:itch|surface)\b)|(?<=(?:^|[.!?…\n])\s*)\b(?:strike|delete) that\b(?=\s*(?:[,.;:!?]|$)))[,.;:!?]*\s*";
    /// Small words that show it is English, and that German, Dutch, Danish and Portuguese don't have.
    const string english = @"\b(?:the|and|you|it|my|this|that|with|are|she|they|(?-i:I)|i['’]m|don['’]t|please)\b";
    /// After one of these a sentence isn't over, whatever the recognizer writes when somebody stops to think there.
    const string opens = "the|a|an|my|your|our|their|and|or|but|because|if|than|every|very";
    /// Words that go on with a sentence, so nothing was finished before them.
    const string goes = "and|or|but|because|so|which|who|that|than|then|with|without|for|to|in|on|at|of|from|by|as|if|when|while|until|after|before|about|into|not|nor|yet|also|too|like|including|except";
    /// The words as text, or null when nothing is left. before: what stands left of the cursor, as far as the app tells. after: the sentence that was dictated just before this one and still stands there, in hands-free. A pause has ended it.
    public static string? Text(string said, string before = "", Place place = Place.Text, IReadOnlyCollection<string>? names = null, string after = "") {
        var t = said.Replace('\n', ' ').Trim(); if (t.Length == 0) return null;
        // What the voice does while the head is still thinking. "Um" and "er" are words in other languages, so without English around them they need a break on both sides.
        t = Swap(t, @"(?<![\p{L}\p{N}'’-])(?:u+h+m*|u+mm+|e+r+m+|e+rr+|h+m+m*|m+h+m+" + (Rx.Hit(english, t) ? "|um|er" : @"|(?<=(?:^|[,.…!?])\s*)(?:um|er)(?=\s*(?:[,.…]|$))") + @")(?![\p{L}\p{N}'’-])\s*[,.…]*\s*", " "); t = Swap(t, $@"\b({smalls})(?:[,\s]+\1\b)+", "$1");
        // "Scratch that" takes back the sentence before it. "I will delete that folder" and "scratch that itch" are what somebody wants to write.
        while (Rx.Of(scrap).Match(t) is { Success: true } m) { var left = t[..m.Index]; int cut = left.LastIndexOfAny(['.', '!', '?', '\n']); t = (cut < 0 ? "" : left[..(cut + 1)] + " ") + t[(m.Index + m.Length)..]; }
        t = Swap(t, @"[,;:]?\s*" + layout + @"\s*[,.;:]*\s*", "\u0001$1\u0002"); t = t.Replace("\u0001line\u0002", "\n", StringComparison.OrdinalIgnoreCase).Replace("\u0001paragraph\u0002", "\n\n", StringComparison.OrdinalIgnoreCase);
        t = Rx.Swap(t, @"[ \t]{2,}", " "); t = Rx.Swap(t, @"[ \t]+([,.;:!?…])", "$1"); t = Rx.Of($@"\b({opens})\.\s+(\p{{L}}[\p{{L}}'’]*)").Replace(t, m => m.Groups[1].Value + " " + (Plain(m.Groups[2].Value, names) ? char.ToLowerInvariant(m.Groups[2].Value[0]) + m.Groups[2].Value[1..] : m.Groups[2].Value)); t = Rx.Swap(t, @"^[ \t,.;:]+(?=[\p{L}\p{N}“""(])", said.TrimStart().StartsWith("...") ? "$0" : ""); t = Rx.Swap(t, @"[ \t]*\n[ \t]*", "\n");
        t = Rx.Swap(t, @"(?<=\n)\p{Ll}", "\u0003$0"); t = string.Concat(t.Select((c, i) => i > 0 && t[i - 1] == '\u0003' ? char.ToUpperInvariant(c) : c)).Replace("\u0003", ""); if (t.Trim(' ', '.', ',').Length == 0 && !t.Contains('\n')) return null;
        if (place != Place.Text) { t = Rx.Swap(t, @"\s*\n+\s*", " ").Trim(); if (Rx.Hit(@"[^.]\.$", t) && !Rx.Hit(@"\b(e\.g|i\.e|etc|inc|ltd|mr|mrs|dr|vs)\.$", t)) t = t[..^1]; if (t.Length == 0) return null; }
        var end = before.TrimEnd(' ', '\t'); char last = end.Length > 0 ? end[^1] : '\n'; bool fresh = last is '\n' or '\r' or '.' or '!' or '?' or '…' or '।';
        // Two whole sentences with a pause between them, and the recognizer left out the full stop of the first.
        if (place == Place.Text && Ended(after, t) && end.EndsWith(after.TrimEnd().Suf(8), StringComparison.Ordinal)) return ". " + First(t);
        if (place == Place.Raw) { if (Plain(t, names)) t = char.ToLowerInvariant(t[0]) + t[1..]; }
        else if (fresh) t = First(t); else if (last is not ('"' or '“' or ':' or '-' or '•' or '*' or '>') && Plain(t, names)) t = char.ToLowerInvariant(t[0]) + t[1..];
        // A space between what was there and what comes, but not after an opening bracket or at the start of a line.
        bool gap = before.Length > 0 && !char.IsWhiteSpace(before[^1]) && before[^1] is not ('(' or '[' or '{' or '“' or '"' or '\'' or '‘' or '/' or '@' or '#' or '\\') && t[0] is not ('\n' or ',' or '.' or ';' or ':' or '!' or '?' or ')'); return (gap ? " " : "") + t;
    }
    static bool Ended(string one, string two) => Count(one) > 2 && Count(two) > 2 && char.IsLetterOrDigit(one.TrimEnd()[^1]) && char.IsUpper(two[0]) && !Rx.Hit($@"\b({opens}|{smalls}|from|into|about|as|not|can|could|would|should|must|has|have|had|do|does|did)$", one.TrimEnd()) && !Rx.Hit($"^({goes})\\b", two);
    /// The first word has its capital only because it stood at the start. Names, "I" and shortened names keep theirs.
    static bool Plain(string t, IReadOnlyCollection<string>? names) {
        var w = Rx.First(@"^\p{L}[\p{L}'’]*", t) ?? ""; if (w.Length == 0 || !char.IsUpper(w[0]) || w is "I" || Rx.HitCase(@"^I['’]", w) || w.Skip(1).Any(char.IsUpper)) return false; if (names?.Any(n => n.Split(' ')[0].Equals(w, StringComparison.OrdinalIgnoreCase)) == true) return false;
        return Rx.Hit($"^({smalls}|{starts})$", w);
    }
    /// Words that begin a sentence and are no name. Anything else might be one, so it keeps its capital.
    const string starts = "that|these|those|there|then|than|because|as|also|just|please|can|could|would|should|do|does|did|don't|not|no|yes|have|has|had|let|let's|when|where|what|which|who|why|how|all|any|some|more|most|maybe|about|after|before|from|by|into|over|make|send|open|check|see|look|go|get|give|take|tell|ask|call|write|read|use|try|add|remove|change|fix|run|show|find|thanks|thank|hello|hi|here|now|today|tomorrow|yesterday|next|last|first|only|still|even|while|until|since|or|nor|yet|it's|that's|there's|we're|you're|they're|we'll|you'll|he's|she's|what's|git|npm|cd|ls|dir|python|dotnet";
    static string First(string t) { for (int i = 0; i < t.Length; i++) { if (char.IsLetter(t[i])) return t[..i] + char.ToUpperInvariant(t[i]) + t[(i + 1)..]; if (t[i] is not (' ' or '\n' or '"' or '“' or '(' or '\'')) return t; } return t; }
    /// How often Backspace has to be pressed to take t out again. left: what stands before the cursor. 0: it isn't there as it was typed, so something else would be deleted.
    /// Apps write a space, a line end and quotes in their own way. Everything else has to be the same, from the last letter to the first.
    public static int Taken(string left, string t) {
        var a = Seen(left); var b = Seen(t.Replace("\r", "")); return b.Count > 0 && a.Count >= b.Count && a.Skip(a.Count - b.Count).SequenceEqual(b) ? b.Count : 0;
    }
    /// What is left of t after so many of those presses.
    public static string Front(string t, int presses) { var l = Seen(t.Replace("\r", "")); return string.Concat(l.Take(Math.Max(0, l.Count - presses))); }
    /// Many apps take a Hindi letter apart, one press for each of its signs, so after that many there is a rest. first: what stood before the cursor when all of it was there. now: what stands there since. How many more it takes, and 0 when that isn't certain.
    public static int Rest(string first, string now, string t) {
        var a = Seen(first); int n = Taken(first, t); if (n == 0) return 0; string p = string.Concat(a.Take(a.Count - n)), s = string.Concat(Seen(t.Replace("\r", ""))), x = string.Concat(Seen(now)); int k = s.Length - n;          // each press took exactly one sign
        return k > 0 && (p == "" ? x == s[..k] : x.EndsWith(p + s[..k], StringComparison.Ordinal)) ? k : 0;
    }
    static List<string> Seen(string s) { var l = new List<string>(); var e = System.Globalization.StringInfo.GetTextElementEnumerator(s); while (e.MoveNext()) l.Add(e.GetTextElement() is var x && string.IsNullOrWhiteSpace(x) ? " " : x is "’" or "‘" ? "'" : x is "“" or "”" ? "\"" : x); return l; }
    /// The whole sentence was only about the text before it.
    public static bool Scraps(string said) => Rx.Hit(@"^\W*(?:(?:please|no|oops|sorry)\W+)?(?:scratch|strike|delete|undo) that\W*$", said);
    /// line: there is room for only one.
    public static Place For(string role, string name, bool shell, bool line) => shell ? Place.Raw : line || Rx.Hit(@"\b(search|find|address and search|address bar|url|filter|suche|buscar|rechercher)\b|खोज", name) && !Rx.Hit(@"\b(message|chat|prompt|reply|comment|write)\b", name) ? Place.Search : Place.Text;
    public static int Count(string t) => t.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
}
