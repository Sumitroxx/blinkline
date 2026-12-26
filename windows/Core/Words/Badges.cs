// Badges: the small numbers over everything that can be clicked. What a sentence says about them, and where each one goes.
// Only text and places, no screen: the checks cover all of it.
namespace Blinkline;

public static class Badges {
    public enum Ask { Show, Hide }
    /// The number that was said, and how to click it. Bare: the number stood alone, without a word such as "click" or "number".
    public readonly record struct Pick(int Number, bool Right = false, bool Twice = false, bool Bare = false);
    /// One number on the screen: the control it belongs to, and the place of the small plate itself. All of it in pixels of the screen.
    public sealed record Badge(int Number, Aim.Item Item, double X, double Y, double W, double H);

    // MARK: what was said

    const string lead = "^(?:(?:hey|hi|ok|okay|um|uh|hmm|so|and|then|now|please|just|blinky|can you|could you|will you|let s|aur|phir|और|फिर|प्लीज) )+", tail = "(?: (?:please|now|for me|thanks|thank you|ji|na|yaar|जी|प्लीज))+$";
    /// Small letters, digits and single spaces, without the words people say around it. "ँ" and "ं" are written for the same sound.
    static string Flat(string t) => string.Join(" ", Letters.Cut(string.Concat(Letters.Fold(Text.Tidy(t)).Replace('\u0901', '\u0902').Select(c => char.IsDigit(c) ? (char)('0' + (int)char.GetNumericValue(c)) : c)))).Put(lead, "").Put(tail, "");
    const string sign = "(?:numbers?|nambar|nambers?|नंबर|नम्बर|नंबर्स|नम्बर्स)";
    static readonly string show = $"(?:show|display|turn on|switch on|bring up|bring back)(?: me| us)?(?: all)?(?: the)?(?: click)? numbers(?: again| back| on (?:the screen|screen|everything|the buttons|all buttons))?|show number|number (?:them|everything|all|all of them|the buttons|all (?:the )?buttons|the screen)(?: again)?|numbers(?: again| on| back)?"
        + $"|(?:mujhe |sab (?:pe |par )|मुझे |सब (?:पर |पे ))?{sign} (?:dikhao|dikha do|dikha|dikhaiye|dikhana|lagao|laga do|chalu karo|on karo|दिखाओ|दिखा दो|दिखाइए|दिखाएं|दिखाना|लगाओ|लगा दो|चालू करो)";
    static readonly string hide = "(?:hide|remove|clear|close|dismiss|turn off|switch off|take away|take off|get rid of|stop(?: showing)?|no more|end|exit|don t show|do not show)(?: me)?(?: all)?(?: the| these| those)? (?:numbers?|badges)(?: mode| again)?|numbers? (?:off|away|gone)|without numbers"
        + $"|{sign} (?:hatao|hata do|hata|hatado|band karo|band kar do|chupao|chhupao|chupa do|chhupa do|mat dikhao|हटाओ|हटा दो|बंद करो|बंद कर दो|छुपाओ|छुपा दो|छिपाओ|मत दिखाओ)";
    const string over = "done|(?:i m|i am|we re|we are|all) (?:all )?(?:done|finished)|finished|that s it|thats it|hide|(?:hide|remove|clear) (?:them|those|these|all)|ho gaya|hogaya|bas|हो गया|बस";
    /// Should the numbers come or go? up: they are there now, and then "done" is enough.
    public static Ask? Asks(string t, bool up = false) { var p = Flat(t); return p == "" || p.Length > 60 ? null : Letters.Full(hide, p) != null || up && Letters.Full(over, p) != null ? Ask.Hide : Letters.Full(show, p) != null ? Ask.Show : null; }

    const string how = "(?:(right|double|left|single|राइट|डबल) ?)?(?:clicks?|klick|klik|tap|क्लिक|टैप)", word = "(?:numbers?|num|nambar|badge|button|नंबर|नम्बर)", at = "(?: pe| par| ko| wala| wale| wali| पे| पर| को| वाला| वाले| वाली)?";
    static readonly string before = $"(?:{how}|press|hit|push|select|choose|pick|open|go to)(?: on| onto| to| the)*(?: {word}| no)? (.+)", named = $"(?:the )?{word} (.+)",
        after = $"(?:{word} )?(.+?)(?: {word})?{at}(?: {how}(?: karo| kar do| kardo| karna| kar| करो| कर दो| करें| करना)?| dabao| daba do| dabaiye| kholo| khol do| chuno| select karo| दबाओ| दबा दो| दबाएं| दबाइए| खोलो| खोल दो| चुनो)", behind = $"(.+?) {word}{at}";
    /// The number, when the sentence is nothing but that: "twelve", "2 5", "click number 7", "बारह दबाओ". "Five minutes" and "at 5" are about something else.
    public static Pick? Said(string t) {
        t = Text.Tidy(t); if (t.Length > 60 || t.Has(@"\d[.,]\d") || !t.All(c => Letters.Part(c) || char.IsWhiteSpace(c) || ".,!?-–—#'’\"“”…।".Contains(c))) return null;          // a time, a price or a sum is no number on the screen
        var p = Flat(t).Put("^(?:(?:no|yes|yeah|nahi|haan|acha|accha|नहीं|हां|अच्छा) )+", ""); var whole = Phrases.Plain(t); if (p.EndsWith("the one") || whole == "no one" || whole != p && (alike.ContainsKey(p) || p is "do" or "दो")) return null;          // "and for", "please do" and "no one" are only talk
        if (Value(p) is { } n) return new(n, Bare: true);
        foreach (var (rule, num, kind) in new[] { (before, 2, 1), (named, 1, 0), (after, 1, 2), (behind, 1, 0) }) if (Letters.Full(rule, p) is { } m && Value(m[num]) is { } v) { var k = kind == 0 ? "" : m[kind]; return new(v, k is "right" or "राइट", k is "double" or "डबल"); }
        return null;
    }
    /// How long a pause may last after such a sentence. After "two" or "twenty" another digit may follow. Null: it isn't about the numbers.
    public static double? Pause(string t, bool up) => Asks(t, up) != null ? .5 : up && Said(t) is { Number: var n } ? n is > 0 and < 10 || n < 100 && n % 10 == 0 ? .65 : .45 : null;

    static readonly string[] small = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"], tens = ["twenty", "thirty", "forty fourty", "fifty", "sixty", "seventy", "eighty", "ninety"];
    /// From 1 to 50, in the spellings that recognizers write.
    static readonly string[] hindi = ["ek एक", "do दो", "teen तीन", "char chaar चार", "paanch panch पांच पाञ्च", "chhe chhah chhai chah cheh chhay छह छः छे छ छै", "saat sat सात", "aath aat ath आठ", "nau नौ", "das dus दस",
        "gyarah gyaarah gyara gyaara ग्यारह", "barah baarah bara baara बारह", "terah tehrah teraah तेरह", "chaudah chauda choudah chodah चौदह", "pandrah pandra pandhrah pundrah पंद्रह पन्द्रह", "solah sola सोलह", "satrah satra sattrah सत्रह सतरह", "atharah athara attharah atthara अठारह अट्ठारह", "unnis unnees unis उन्नीस", "bees bis बीस",
        "ikkis ikkees ikis ekkis इक्कीस", "bais baais baees बाईस बाइस", "teis teyis teees तेईस तेइस", "chaubis chaubees chobis चौबीस", "pachis pachees pacchis pachchis pachchees पच्चीस पचीस", "chhabbis chabbis chhabbees chabbees छब्बीस", "sattais sattaais satais sattaees सत्ताईस सत्ताइस", "atthais atthaais athais attthais अट्ठाईस अठाईस अट्ठाइस", "untis unatis untees unattis उनतीस उन्तीस", "tees tis तीस",
        "ikattis iktis ikatis ikattees इकतीस इकत्तीस", "battis batis battees बत्तीस", "taintis taintees tentis tetis तैंतीस तेंतीस तैतीस", "chauntis chauntees chautis chautees चौंतीस चौतीस", "paintis paintees pentis पैंतीस पैतीस", "chhattis chattis chhattees छत्तीस", "saintis saintees sentis सैंतीस सैतीस", "adtis artis adtees arhtis अड़तीस", "untalis untaalis unchalis unchaalis उनतालीस उन्तालीस", "chalis chaalis chalees चालीस",
        "iktalis iktaalis ikatalis इकतालीस", "bayalis bayaalis byalis bealis बयालीस बियालीस", "taintalis taintaalis tentalis tetalis तैंतालीस तेंतालीस तैतालीस", "chauvalis chauvaalis chavalis chauwalis चौवालीस चवालीस चौंवालीस", "paintalis paintaalis pentalis पैंतालीस पैतालीस", "chhiyalis chhiyaalis chiyalis छियालीस", "saintalis saintaalis sentalis सैंतालीस सैतालीस", "adtalis adtaalis artalis अड़तालीस", "unchas unanchas unachas उनचास उन्चास", "pachas pachaas पचास"];
    /// A word that stands for two numbers would end every check at once, so none slips in.
    static readonly Dictionary<string, int> words = new[] { small.Select((w, i) => (w, i)), tens.Select((w, i) => (w, i * 10 + 20)), hindi.Select((w, i) => (w, i + 1)) }.SelectMany(l => l).SelectMany(x => x.Item1.Parts().Select(w => (w: Letters.Fold(w), n: x.Item2))).ToDictionary(x => x.w, x => x.n);
    static readonly HashSet<string> hundred = ["hundred", "sau", "सौ"];
    /// Words that only sound like a number. They count where nothing else fits: all alone, as in "click for", or after "twenty".
    static readonly Dictionary<string, int> alike = new() { ["to"] = 2, ["too"] = 2, ["for"] = 4, ["fore"] = 4, ["won"] = 1, ["ate"] = 8, ["tree"] = 3 };
    static int? Value(string s) {
        var w = s.Parts(); if (w.Length > 1 && w[0] == "a" && hundred.Contains(w[1])) w = w[1..]; if (w.Length is 0 or > 5) return null; var v = new List<int>();
        for (int i = 0; i < w.Length; i++) {
            bool last = i == w.Length - 1; if (w[i].Length < 4 && w[i].All(char.IsAsciiDigit)) v.Add(int.Parse(w[i])); else if (words.TryGetValue(w[i], out var x)) v.Add(x);
            else if (hundred.Contains(w[i])) { if (v.Count == 0) v.Add(100); else if (v.Count == 1 && v[0] is > 0 and < 10) v[0] *= 100; else return null; }
            else if (w[i] is "and" or "aur" && i > 0 && !last && v[^1] >= 100) { } else if (w[i] is "oh" or "o" && i > 0 && !last) v.Add(0);
            else if (alike.TryGetValue(w[i], out var y) && last && (i == 0 || i == 1 && Ten(v[0]))) v.Add(y); else return null;
        }
        if (v.Count == 1) return v[0]; if (v.Count < 4 && v[0] > 0 && v.All(x => x < 10)) return v.Aggregate((a, b) => a * 10 + b);          // one digit after the other: "two five"
        if (Whole(v) is { } n) return n; return Whole(v[1..]) is not { } r ? null : v[0] >= 100 && v[0] % 100 == 0 ? v[0] + r : v[0] is > 0 and < 10 && r > 9 ? v[0] * 100 + r : null;          // "a hundred and five", "one twenty"
    }
    static bool Ten(int n) => n is >= 20 and < 100 && n % 10 == 0;
    /// "Twelve", or "twenty five" in two pieces.
    static int? Whole(List<int> v) => v.Count == 1 && v[0] is > 0 and < 100 ? v[0] : v.Count == 2 && Ten(v[0]) && v[1] is > 0 and < 10 ? v[0] + v[1] : null;

    // MARK: where they go

    public const int Most = 120;
    /// The same control as before, also when the page has made it anew.
    public static bool Same(Aim.Item a, Aim.Item b) => a.N == b.N || a.Role == b.Role && a.Name == b.Name && Math.Abs(a.X - b.X) < 2 && Math.Abs(a.Y - b.Y) < 2;
    static double Common(Aim.Item a, Aim.Item b) { double w = Math.Min(a.X + a.W, b.X + b.W) - Math.Max(a.X, b.X), h = Math.Min(a.Y + a.H, b.Y + b.H) - Math.Max(a.Y, b.Y); return w > 0 && h > 0 ? w * h : 0; }
    /// How much of the smaller one lies in the other, from 0 to 1.
    public static double Inside(Aim.Item a, Aim.Item b) => Common(a, b) / Math.Max(1, Math.Min(a.W * a.H, b.W * b.H));
    /// A link and the button in it are often one thing, and a row and its only link too. It gets one number, for the one that tells Guard the most: with a name, and a button before a link.
    static List<Aim.Item> Once(List<Aim.Item> l) {
        static int rank(Aim.Item i) => (i.Name.Length > 0 ? 2 : 0) + (i.Role is "button" or "menu item" or "menu button" ? 1 : 0); static bool plain(Aim.Item i) => i.Role is "row" or "link" or "option" or "button" or "tab" or "menu item" or "menu button"; var gone = new HashSet<int>();
        for (int a = 0; a < l.Count; a++) for (int b = a + 1; b < l.Count && !gone.Contains(a) && l[b].Y < l[a].Y + l[a].H; b++) {
            if (gone.Contains(b)) continue; Aim.Item i = l[a], k = l[b]; double p = i.W * i.H, q = k.W * k.H; if (!(Common(i, k) > .8 * Math.Max(p, q) || i.Name.Length > 0 && i.Name == k.Name && plain(i) && plain(k) && Inside(i, k) > .9)) continue;
            gone.Add(rank(i) != rank(k) ? rank(i) > rank(k) ? b : a : p < q ? b : a);
        }
        return [.. l.Where((_, i) => !gone.Contains(i))];
    }
    /// Gives every control its number, from top to bottom and from left to right, and finds a free place for each plate.
    /// scale: how many pixels one point has on this screen. was: what stands there now. When most of that is still there, everything keeps its number, because somebody may be about to say it.
    public static List<Badge> Lay(IEnumerable<Aim.Item> items, double left, double top, double right, double bottom, double scale, IReadOnlyList<Badge>? was = null, int most = Most) {
        double s = Math.Clamp(scale, 1, 5), tall = Math.Round(16 * s); double mid(Aim.Item i) => i.H > 60 * s ? i.Y + 20 * s : i.Y + i.H / 2;          // something tall counts where its number stands: at its top
        bool within(Aim.Item i) { double x = i.X + i.W / 2, y = i.Y + i.H / 2; return i.W >= 5 && i.H >= 5 && i.Role is not ("taskbar item" or "dock item") && x >= left && x < right && y >= top && y < bottom; }
        var l = Once([.. items.Where(within).OrderBy(i => i.Y).ThenBy(i => i.X)]); int? old(Aim.Item i) => was?.FirstOrDefault(b => Same(b.Item, i))?.Number; if (was != null && l.Count(i => old(i) != null) * 2 < was.Count) was = null;
        if (l.Count > most) l = [.. l.OrderBy(i => old(i) != null ? 0 : i.Name.Length > 0 ? 1 : 2).Take(most)]; l = [.. l.OrderBy(mid)]; var order = new List<Aim.Item>();
        for (int a = 0, b; a < l.Count; a = b) { b = a; while (b < l.Count && mid(l[b]) - mid(l[a]) <= 12 * s) b++; order.AddRange(l[a..b].OrderBy(i => i.X).ThenBy(i => i.Y)); }          // what stands side by side is one line, even when it isn't exactly level
        int next = was is { Count: > 0 } ? was.Max(b => b.Number) : 0; var used = new HashSet<int>(); var o = new List<Badge>();
        foreach (var (i, n) in order.Select(i => (i, n: old(i) is { } k && used.Add(k) ? k : ++next)).OrderBy(x => was != null && x.n <= was.Max(b => b.Number) ? 0 : 1)) {
            double w = Math.Round(Math.Max(16, 9 + 6 * n.ToString().Length) * s); bool line = i.H <= 26 * s && i.W >= 40 * s;          // before a line of text, so its first letters stay readable. On the corner of everything else
            var (x, y) = Free(o, Math.Round(line ? i.X - w + 4 * s : i.X - w * .3), Math.Round(line ? i.Y + (i.H - tall) / 2 : i.Y - tall * .35), w, tall, left, top, right, bottom); o.Add(new(n, i, x, y, w, tall));
        }
        return [.. o.OrderBy(b => b.Number)];
    }
    /// The free place that is nearest. When everything around is taken, it stays where it is.
    static (double, double) Free(List<Badge> done, double x, double y, double w, double h, double left, double top, double right, double bottom) {
        x = Math.Clamp(x, left, Math.Max(left, right - w)); y = Math.Clamp(y, top, Math.Max(top, bottom - h)); var near = done.Where(b => Math.Abs(b.X - x) < 5 * w && Math.Abs(b.Y - y) < 5 * h).ToList();
        bool hits(double a, double c) => near.Any(b => a < b.X + b.W && b.X < a + w && c < b.Y + b.H && b.Y < c + h); if (!hits(x, y)) return (x, y);
        double[] xs = [x, .. near.SelectMany(b => new[] { b.X + b.W + 1, b.X - w - 1 })], ys = [y, .. near.SelectMany(b => new[] { b.Y + b.H + 1, b.Y - h - 1 })]; var best = (x, y); double far = double.MaxValue;
        foreach (var a in xs) foreach (var c in ys) { double d = Math.Abs(a - x) + Math.Abs(c - y); if (d < far && Math.Abs(a - x) <= 2.5 * w && Math.Abs(c - y) <= 2.5 * h && a >= left && a + w <= right && c >= top && c + h <= bottom && !hits(a, c)) { far = d; best = (a, c); } } return best;
    }
}
