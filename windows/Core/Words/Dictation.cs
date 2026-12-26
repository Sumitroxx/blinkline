// Dictation: what you say becomes text at the cursor, the way you would have typed it. No AI and no network, only these rules.
// They take out what nobody types, such as "um" or the same small word twice, and leave everything else exactly as it was said.
using System.Text.RegularExpressions;
namespace Blinkline;

public static class Dictation {
    /// What the place wants. Search: one line without a full stop. Raw: a terminal or code, where a capital or a full stop would be wrong, and a line end would run it.
    public enum Place { Text, Search, Raw }
    static string Swap(string s, string p, string w) => Rx.Swap(s, p, w, true);
    const string smalls = "the|a|an|to|of|in|on|at|is|are|was|and|or|but|i|we|you|he|she|it|they|my|your|our|for|with|this|if|so|will|be";
    /// A new line only when it was said as an order. "A new line of products" stays.
    const string layout = @"(?<!\b(?:a|the|this|that|our|my|your|their|his|her|its|another|every|each|one|some|any|whole|brand|first|second|last)\s)\b(?:new|next) (line|paragraph)\b(?!\s+(?:of|for|in|is|was|are|and|or|to|with|about|has|at|that|which|items?|manager|up)\b)";
    /// The words as text, or null when nothing is left. before: what stands left of the cursor, as far as the app tells.
    public static string? Text(string said, string before = "", Place place = Place.Text, IReadOnlyCollection<string>? names = null) {
        var t = said.Replace('\n', ' ').Trim(); if (t.Length == 0) return null;
        // What the voice does while the head is still thinking.
        t = Swap(t, @"(?<![\p{L}\p{N}'’-])(?:u+h+m*|u+m+|e+r+m*|h+m+m*|m+h+m+)(?![\p{L}\p{N}'’-])\s*[,.…]*\s*", " "); t = Swap(t, $@"\b({smalls})(?:[,\s]+\1\b)+", "$1");
        // "Scratch that" takes back the sentence before it.
        while (Rx.Of(@"[,.;:!?\s]*\b(?:scratch|strike|delete) that\b[,.;:!?]*\s*").Match(t) is { Success: true } m) { var left = t[..m.Index]; int cut = left.LastIndexOfAny(['.', '!', '?', '\n']); t = (cut < 0 ? "" : left[..(cut + 1)] + " ") + t[(m.Index + m.Length)..]; }
        t = Swap(t, @"[,;:]?\s*" + layout + @"\s*[,.;:]*\s*", "\u0001$1\u0002"); t = t.Replace("\u0001line\u0002", "\n", StringComparison.OrdinalIgnoreCase).Replace("\u0001paragraph\u0002", "\n\n", StringComparison.OrdinalIgnoreCase);
        t = Rx.Swap(t, @"[ \t]{2,}", " "); t = Rx.Swap(t, @"[ \t]+([,.;:!?…])", "$1"); t = Rx.Swap(t, @"^[ \t,.;:]+(?=[\p{L}\p{N}“""(])", said.TrimStart().StartsWith("...") ? "$0" : ""); t = Rx.Swap(t, @"[ \t]*\n[ \t]*", "\n");
        t = Rx.Swap(t, @"(?<=\n)\p{Ll}", "\u0003$0"); t = string.Concat(t.Select((c, i) => i > 0 && t[i - 1] == '\u0003' ? char.ToUpperInvariant(c) : c)).Replace("\u0003", ""); if (t.Trim(' ', '.', ',').Length == 0 && !t.Contains('\n')) return null;
        if (place != Place.Text) { t = Rx.Swap(t, @"\s*\n+\s*", " ").Trim(); if (Rx.Hit(@"[^.]\.$", t) && !Rx.Hit(@"\b(e\.g|i\.e|etc|inc|ltd|mr|mrs|dr|vs)\.$", t)) t = t[..^1]; }
        var end = before.TrimEnd(' ', '\t'); char last = end.Length > 0 ? end[^1] : '\n'; bool fresh = last is '\n' or '\r' or '.' or '!' or '?' or '…' or '।';
        if (place == Place.Raw) { if (Plain(t, names)) t = char.ToLowerInvariant(t[0]) + t[1..]; }
        else if (fresh) t = First(t); else if (last is not ('"' or '“' or ':' or '-' or '•' or '*' or '>') && Plain(t, names)) t = char.ToLowerInvariant(t[0]) + t[1..];
        // A space between what was there and what comes, but not after an opening bracket or at the start of a line.
        bool gap = before.Length > 0 && !char.IsWhiteSpace(before[^1]) && before[^1] is not ('(' or '[' or '{' or '“' or '"' or '\'' or '‘' or '/' or '@' or '#' or '\\') && t[0] is not ('\n' or ',' or '.' or ';' or ':' or '!' or '?' or ')'); return (gap ? " " : "") + t;
    }
    /// The first word has its capital only because it stood at the start. Names, "I" and shortened names keep theirs.
    static bool Plain(string t, IReadOnlyCollection<string>? names) {
        var w = Rx.First(@"^\p{L}[\p{L}'’]*", t) ?? ""; if (w.Length == 0 || !char.IsUpper(w[0]) || w is "I" || Rx.HitCase(@"^I['’]", w) || w.Skip(1).Any(char.IsUpper)) return false; if (names?.Any(n => n.Split(' ')[0].Equals(w, StringComparison.OrdinalIgnoreCase)) == true) return false;
        return Rx.Hit($"^({smalls}|{starts})$", w);
    }
    /// Words that begin a sentence and are no name. Anything else might be one, so it keeps its capital.
    const string starts = "that|these|those|there|then|than|because|as|also|just|please|can|could|would|should|do|does|did|don't|not|no|yes|have|has|had|let|let's|when|where|what|which|who|why|how|all|any|some|more|most|maybe|about|after|before|from|by|into|over|make|send|open|check|see|look|go|get|give|take|tell|ask|call|write|read|use|try|add|remove|change|fix|run|show|find|thanks|thank|hello|hi|here|now|today|tomorrow|yesterday|next|last|first|only|still|even|while|until|since|or|nor|yet|it's|that's|there's|we're|you're|they're|we'll|you'll|he's|she's|what's|git|npm|cd|ls|dir|python|dotnet";
    static string First(string t) { for (int i = 0; i < t.Length; i++) { if (char.IsLetter(t[i])) return t[..i] + char.ToUpperInvariant(t[i]) + t[(i + 1)..]; if (t[i] is not (' ' or '\n' or '"' or '“' or '(' or '\'')) return t; } return t; }
    /// The whole sentence was only about the text before it.
    public static bool Scraps(string said) => Rx.Hit(@"^\W*(?:(?:please|no|oops|sorry)\W+)?(?:scratch|strike|delete|undo) that\W*$", said);
    public static Place For(string role, string name, bool shell, bool url) => shell ? Place.Raw : url || Rx.Hit(@"\b(search|find|address and search|address bar|url|filter|suche|buscar|rechercher)\b|खोज", name) && !Rx.Hit(@"\b(message|chat|prompt|reply|comment|write)\b", name) ? Place.Search : Place.Text;
    public static int Count(string t) => t.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length;
}
