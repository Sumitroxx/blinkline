// Reflex: the everyday things the helper does at once, without asking the AI. Most take a few milliseconds.
// Opening an app or a site even starts while you are still talking, because that can do no harm.
// This part only says what has to be done, as a Move. The app does it.
namespace Blinkline;

/// One thing to do. Kind, and what Arg, N and Target mean with it:
///   app         open the app Arg, which is started by Target. Reports what went wrong
///   web         open the address Arg in the browser
///   key         press the keys Arg, written as "ctrl+t". N times when N is more than one: then All makes N moves of it, and each can be taken back
///   scroll      Arg up or down, N pages, where the pointer or the reading place is
///   window      Arg minimize, maximize, left half, right half, fullscreen or exit fullscreen. Target: the app's name, "" for the one in front. Reports what went wrong
///   layout      Arg sides: Target names the left and the right window, one on each line. only: everything but the window in front goes away. back: they return. Reports what went wrong
///   media       Arg play, pause, next or prev. Play and pause do nothing when it is already so
///   volume      Arg up or down by N percent, or set to N percent
///   brightness  the same
///   mute        Arg on or off
///   dark        Arg on or off
///   timer       N minutes
///   break       N minutes
///   note        add Arg to the notes
///   awake       Arg on or off
///   power       Arg beast or normal
///   answer      nothing to do: Say is the answer, Arg only the result
///   copy        the result Arg of a sum goes to the clipboard
///   type        type Arg where the cursor is. Reports what went wrong
/// Only from the text box, see Phrases.Quick: rewrite (what was copied), lock, quit (the app Arg).
/// Loose: the app was only guessed from the start of its name or its sound. Then something on the screen with that name comes first.
/// Shows: something on the screen has to change when it works. Early: may start while you are still talking. More: Claude goes on from there.
public record Move(string Say, string Kind, string Arg = "", double N = 0, string Target = "") {
    public bool Early { get; init; } public bool Answer { get; init; } public bool Loose { get; init; } public bool Shows { get; init; } public bool More { get; init; }
    /// Whoever carries it out looks whether it worked, and says what went wrong.
    public bool Checks => Kind is "app" or "window" or "layout" or "type";
}
public static class Reflex {
    /// What it needs to know about the PC right now.
    public record World {
        public IReadOnlyList<(string Name, string Target)> Apps { get; init; } = [];
        /// In a session, a name alone does nothing: it may just be talk. "Open YouTube" still works.
        public bool Strict { get; init; }
        public bool Playing { get; init; } = true;
        /// A music app is in front, so "next" is about the song.
        public bool Music { get; init; }
        /// May this app be opened? See Guard.
        public Func<(string Name, string Target), bool> Allowed { get; init; } = _ => true;
        /// The windows that are open, only asked for when a sentence is about their places. Hidden: "only this window" has put some away.
        public Func<IReadOnlyList<(string App, string Program, string Title)>> Windows { get; init; } = () => []; public bool Hidden { get; init; }
        /// A browser is in front, and its page plays a video whose keys are known, see Watches. Captions: are they on? Null: nobody can tell.
        public bool Browser { get; init; } public bool Video { get; init; } public bool? Captions { get; init; }
        /// The tabs at the top of the browser in front, each with the number of its control.
        public IReadOnlyList<(int N, string Name)> Tabs { get; init; } = [];
        /// The time, and what is in the battery. Battery null: nobody can ask here. It gives null when this PC has none.
        public Func<DateTimeOffset> Clock { get; init; } = () => DateTimeOffset.Now; public Func<(int Percent, bool Charging, bool Plugged)?>? Battery { get; init; }
        public static readonly World Empty = new();
    }
    public static readonly IReadOnlyDictionary<string, string> Sites = new Dictionary<string, string> { ["youtube"] = "https://www.youtube.com", ["gmail"] = "https://mail.google.com", ["google"] = "https://www.google.com", ["github"] = "https://github.com", ["chatgpt"] = "https://chatgpt.com", ["chat gpt"] = "https://chatgpt.com", ["claude ai"] = "https://claude.ai",
        ["google maps"] = "https://maps.google.com", ["google images"] = "https://images.google.com", ["google photos"] = "https://photos.google.com", ["google news"] = "https://news.google.com", ["google translate"] = "https://translate.google.com", ["google meet"] = "https://meet.google.com", ["google slides"] = "https://slides.google.com", ["google keep"] = "https://keep.google.com", ["instagram"] = "https://www.instagram.com", ["linkedin"] = "https://www.linkedin.com", ["twitter"] = "https://x.com", ["x"] = "https://x.com", ["facebook"] = "https://www.facebook.com", ["amazon"] = "https://www.amazon.in", ["flipkart"] = "https://www.flipkart.com",
        ["netflix"] = "https://www.netflix.com", ["google drive"] = "https://drive.google.com", ["drive"] = "https://drive.google.com", ["google docs"] = "https://docs.google.com", ["google sheets"] = "https://sheets.google.com", ["google calendar"] = "https://calendar.google.com", ["whatsapp web"] = "https://web.whatsapp.com",
        ["reddit"] = "https://www.reddit.com", ["wikipedia"] = "https://www.wikipedia.org", ["spotify"] = "https://open.spotify.com", ["hotstar"] = "https://www.hotstar.com", ["figma"] = "https://www.figma.com", ["notion"] = "https://www.notion.so" };
    public static readonly IReadOnlyDictionary<string, string> Searches = new Dictionary<string, string> { ["youtube"] = "https://www.youtube.com/results?search_query=", ["google"] = "https://www.google.com/search?q=", ["google images"] = "https://www.google.com/search?udm=2&q=", ["images"] = "https://www.google.com/search?udm=2&q=", ["amazon"] = "https://www.amazon.in/s?k=", ["flipkart"] = "https://www.flipkart.com/search?q=", ["github"] = "https://github.com/search?q=", ["wikipedia"] = "https://en.wikipedia.org/w/index.php?search=",
        ["google maps"] = "https://www.google.com/maps/search/", ["maps"] = "https://www.google.com/maps/search/", ["spotify"] = "https://open.spotify.com/search/", ["reddit"] = "https://www.reddit.com/search/?q=", ["gmail"] = "https://mail.google.com/mail/u/0/#search/", ["netflix"] = "https://www.netflix.com/search?q=" };
    /// Shortcuts that work in nearly every app. Nothing here sends, deletes or closes unsaved work.
    /// Refresh is F5: in Word and Outlook, Ctrl+R means something else.
    static readonly (string, string, string)[] keys = [
        ("new tab|naya tab|open (a )?new tab", "ctrl+t", "New tab"), ("next tab|agla tab", "ctrl+tab", "Next tab"), ("(previous|last) tab|pichla tab", "ctrl+shift+tab", "Previous tab"), ("(re ?open|bring back) (the )?(last |closed )*tab", "ctrl+shift+t", "Tab is back"),
        ("(go )?back|peeche( jao)?|previous page", "alt+left", "Back"), ("(go )?forward|aage( jao)?", "alt+right", "Forward"), ("refresh|reload( (the |this )?page)?", "f5", "Refreshed"), ("new window", "ctrl+n", "New window"),
        ("zoom in", "ctrl+=", "Bigger"), ("zoom out", "ctrl+-", "Smaller"), ("select (all|everything)", "ctrl+a", "Selected"), ("copy( (this|that|it))?", "ctrl+c", "Copied"), ("paste( (this|that|it))?( here)?", "ctrl+v", "Pasted"),
        ("undo( (this|that|it))?", "ctrl+z", "Undone"), ("redo( (this|that|it))?", "ctrl+y", "Redone"), ("save( (this|it|the file))?", "ctrl+s", "Saved"), ("find( on (this|the) page)?", "ctrl+f", "Find"), ("(go to (the )?)?top|sabse upar", "ctrl+home", "Top"), ("(go to (the )?)?(bottom|end)|sabse neeche", "ctrl+end", "Bottom")];
    /// The ones that belong to Windows itself. They come before the names of apps.
    static readonly (string, string, string)[] system = [
        ("(?:take |get |grab )?(?:a |the )?(?:screen ?shot|screen ?snip)(?: of (?:the |my |this )?screen| lo| le lo)?", "win+shift+s", "Screenshot"), ("show(?: me)?(?: the| my)? desktop|desktop dikhao|minimi[sz]e (?:all|everything)(?: windows)?|(?:hide|minimi[sz]e) all (?:the |my )?windows", "win+d", "Desktop"),
        ("switch (?:the )?(?:apps?|windows?)|alt tab|(?:go to |switch to )?(?:the )?(?:previous|last|other) (?:app|window)", "alt+tab", "Switched")];
    static readonly HashSet<string> visible = ["Next tab", "Previous tab", "Tab is back", "Back", "Forward", "New tab", "New window", "Bigger", "Smaller", "Top", "Bottom", "Screenshot", "Desktop", "Switched"];
    /// Where "play" means that something should start. The search opens at once, and Claude starts the right one.
    static readonly HashSet<string> plays = ["youtube", "spotify", "netflix"];
    static readonly string names = string.Join("|", Searches.Keys.OrderByDescending(k => k.Length).ThenBy(k => k, StringComparer.Ordinal));
    static string[]? Full(string p, string s) => Letters.Full(p, s);
    /// A page of the Settings app, such as ms-settings:nightlight. Only the plain name of a page, and none of the few that begin something as soon as they open, such as looking for updates or setting up a sign-in. Null: this is none.
    public static string? Settings(string what) => Letters.Full("ms-settings:([a-z]+(?:-[a-z]+)*)?", what.Trim().ToLowerInvariant()) is { } m && m[1].Length < 50 && !m[1].Has("-(action|seekerondemand|optin|launch[a-z]*|addphone|direct|isautostartenabled|[a-z]*link)(-|$)|provisioning|repairtoken|assignedaccess") ? "ms-settings:" + m[1] : null;
    /// What a slider is to be set to: "125", "50%", "0.5". lo and hi: its ends. Half of a slider from 0 to 1 is 0.5, also when somebody says 50. Null: no number, or outside of it.
    public static double? Slide(string text, double lo, double hi) {
        var t = text.Trim().Replace(" ", ""); bool part = t.EndsWith('%'); if (hi <= lo || !double.TryParse(t.TrimEnd('%').Replace(',', '.'), System.Globalization.NumberStyles.AllowDecimalPoint | System.Globalization.NumberStyles.AllowLeadingSign, System.Globalization.CultureInfo.InvariantCulture, out var v)) return null;
        if (hi <= 1 && lo >= 0 && (part || v > hi)) v /= 100; return v >= lo && v <= hi ? v : null;
    }
    /// Endings that belong to files. "Report.pdf" is no site. An app that is called like an address, such as Paint.NET, is looked for first.
    static readonly HashSet<string> files = [.. "pdf doc docx xls xlsx ppt pptx txt md csv rtf exe msi lnk bat cmd ps1 zip rar 7z iso png jpg jpeg gif svg webp heic mp3 mp4 wav mov mkv avi srt html htm css js ts json xml yml yaml py cs java cpp h sh sql log ini psd ai blend key pages".Split(' ')];
    /// An address without https://, such as looplane.example or localhost:3000. Null: this is none.
    public static string? Address(string what) {
        var w = what.Trim(); if (Letters.Full(@"(localhost|127\.0\.0\.1)(:\d{2,5})?(/\S*)?", w.ToLowerInvariant()) != null) return "http://" + w;
        return Letters.Full(@"((?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+)([a-z]{2,24})(:\d{2,5})?([/?#]\S*)?", w.ToLowerInvariant()) is { } m && (m[4].Length > 0 || m[1].StartsWith("www.") || !files.Contains(m[2])) ? "https://" + w : null;
    }
    /// More than words to search for: a second step, or something about your own account.
    static bool Steps(string q) => q.Has("\\b(and|then|aur|phir) (then |also |please )?(open|play|click|tell|send|show|add|buy|compare|give|reply|copy|read|pick|choose|write)\\b|\\b(aur|phir)\\b.* (karo|chalao)$|^(kholo|jao|chalo|mera|meri|mere)\\b|^my (last |latest )?(orders?|cart|wishlist|playlists?|subscriptions|channel|inbox|mails?|emails?|drafts?|history|library)\\b|\\b(kholo|khol do|likho|bhejo|bhej do|banao|dikhao|batao|lagao)$");
    /// Small words people say around a command.
    public static string Tidy(string t) => t.ToLowerInvariant().Put("[.?!,]+$", "").Bare().Put("^(hey |ok |okay |um |uh |so |and |then |now |please |just |quickly |can you |could you |will you |i want to |i want you to |let's )+", "").Put("( please| for me| now| quickly| right now| yaar| na| bro| man)+$", "");
    static Move Web(string say, string u, string q = "", bool early = false) => new(say, "web", u + Uri.EscapeDataString(q)) { Early = early };
    static Move Search(string on, string q) => Web("Searching " + Letters.Capital(on), Searches[on], q);

    /// One command, or nil when this needs thinking.
    public static Move? One(string raw, World? world = null) {
        var w = world ?? World.Empty; var s = Tidy(raw); if (s == "") return null; string[]? m;
        // "Gmail pe jao" and "Google kholo" go there, they are no search. And only Claude knows what "it" is in "google it" or "play that song on YouTube".
        if ((m = Full("(.+?) (?:kholo|khol do|khol de|open karo|open kar do|(?:pe|par) (?:jao|chalo|chale|le chalo))", s)) != null && Open(m[1], w) is { } go) return go;
        if (s.Has("^google (it|this|that|karo|kar do|isko|ise)$|^(search|find|look up|play) (for )?(it|this|that|isko|ise)( \\w+)? (on|in) |^note (this|that|it)( down)?$|^google (pe|par) (search karo|dekho)$")) return null;
        // searching: "search YouTube for lo-fi", "search lo-fi on YouTube", "google weather in Delhi"
        // "Find out who built it" is a question, not a search for "out who built it".
        if (!s.Has(@"\bfind out\b") && (m = Full($"(?:search|find|look up)(?: on| in)? ({names}) (?:for )?(.+)", s) ?? Full($"({names}) (?:pe|par|search) (.+?)(?: search karo| dhundo| chalao)?", s)) != null) return Steps(m[2]) ? null : Search(m[1], m[2]) with { More = s.EndsWith(" chalao") && plays.Contains(m[1]) };
        if (!s.Has(@"\bfind out\b") && (m = Full($"(?:search|find|look up|play)(?: for)? (.+) (?:on|in) ({names})", s)) != null) return Steps(m[1]) ? null : Search(m[2], m[1]) with { More = s.StartsWith("play ") && plays.Contains(m[2]) };
        if ((m = Full("google (?:for )?(.+)", s)) != null && !Sites.ContainsKey("google " + m[1])) return Steps(m[1]) ? null : Search("google", m[1]);
        foreach (var (p, key, say) in system) if (Full(p, s) != null) return new(say, "key", key) { Shows = true };
        if (Lay(s, w) is { } lay) return lay; if (Here(s, w) is { } here) return here;
        // opening apps and sites, also "YouTube kholo" and just "YouTube"
        if ((m = Full("(?:open(?: up)?|launch|start|show me|go to|switch to|take me to) (?:the |my )?(.+?)(?: app| website)?", s) ?? Full("(.+?) (?:kholo|khol do|open karo|chalao)", s) ?? (!w.Strict && (Sites.ContainsKey(s) || s.Parts().Length <= 3 && AppNames.Clean(s) is var c && w.Apps.Any(a => AppNames.Clean(a.Name) == c)) ? ["", s] : null)) != null && Open(m[1], w) is { } o) return o;
        // moving around
        if ((m = Full("(?:scroll |page |thoda |go )?(down|up|neeche|upar)(?: (?:a )?(?:bit|little|more|karo))*(?: (a lot))?", s)) != null) { bool up = m[1] is "up" or "upar"; return new(up ? "Scrolling up" : "Scrolling down", "scroll", up ? "up" : "down", m[2] == "" ? 1 : 3) { Shows = true }; }
        foreach (var (p, key, say) in keys) if (Full(p, s) != null) return new(say, "key", key) { Shows = visible.Contains(say) };
        // windows: done and then looked at, see Windows
        if (Full("hide (this|the window|it)", s) != null) return new("Hidden", "window", "minimize");
        const string win = "(?: (?:the |this |my )?(.*?)(?: window| app| screen)?)?";
        foreach (var (p, act, say) in ((string, string, string)[])[("(?:minimi[sz]e|chh?ota karo)" + win, "minimize", "Minimized"), ("(?:maximi[sz]e|enlarge|bada karo)" + win, "maximize", "Maximized"), ("(?:exit|leave|close|get out of) full ?screen()", "exit fullscreen", "Left full screen"), ("(?:make |put )?(?:(?:it|this) )?(?:in |into |go )?full ?screen()", "fullscreen", "Full screen")])
            if ((m = Full(p, s)) != null && m[1].Parts().Length <= 3) return new(say, "window", act, Target: m[1]);
        // sound
        // The player only knows one switch for on and off, so it is pressed only when that leads to what was asked. "Stop" with nothing playing isn't about music.
        if (Full("(?:play|pause|resume|stop)(?: (?:the |this )?(?:music|song|video|it))?|gaana (?:band|chalu) karo", s) != null) return s == "stop" && !w.Playing ? null : new("Done", "media", s.StartsWith("play") || s.StartsWith("resume") || s.Contains("chalu") ? "play" : "pause");
        // "Next" alone is only about music when a music app is in front. In slides, stories or a list it means something else.
        if (Full("(?:next|skip) (?:the |this )?(?:song|track)|agla gaana", s) != null || w.Music && (s is "next" or "skip")) return new("Next", "media", "next");
        if (Full("(?:previous|last) (?:song|track|video)|pichla gaana", s) != null) return new("Previous", "media", "prev");
        if ((m = Full("(?:(?:turn |set )?(?:the )?(volume|sound|brightness) (up|down|badhao|kam karo)|(?:turn|make) it (?:a (?:little |bit |little bit )?|much |even |more )?(up|down|louder|quieter)|(?:a (?:little |bit |little bit )|more )?(louder|quieter)|(?:thoda )?(?:volume|awaaz|awaz) (?:thoda )?(badhao|kam) ?(?:karo)?)", s)) != null) {
            bool up = m[2] + m[3] + m[4] + m[5] is "up" or "badhao" or "louder", light = m[1] == "brightness";
            return new(light ? up ? "Brighter" : "Dimmer" : up ? "Louder" : "Quieter", light ? "brightness" : "volume", up ? "up" : "down", 15);
        }
        if ((m = Full("(?:set |turn |change )?(?:the )?(volume|sound|brightness)(?: to| at| up to| down to)? (\\d{1,3})(?: ?%| percent)?", s)) != null && int.TryParse(m[2], out var n) && n <= 100) return new($"{Letters.Capital(m[1])} {n}%", m[1] == "brightness" ? "brightness" : "volume", "set", n);
        if ((m = Full("(?:turn on |switch to |turn off )?(dark|light)(?: mode)?", s)) != null) { bool dark = m[1] == "dark" != s.StartsWith("turn off"); return new(dark ? "Dark mode" : "Light mode", "dark", dark ? "on" : "off"); }
        if ((m = Full("(?:set |start |put )?(?:a |an )?(?:(\\d{1,3}) ?-?(minutes?|min|hours?) timer|timer (?:for |of )?(\\d{1,3}) ?(minutes?|min|hours?)?)", s)) != null) { _ = int.TryParse(m[1] == "" ? m[3] : m[1], out var t); bool h = (m[2] + m[4]).StartsWith("hour"); if (t > 0) return new($"Timer: {t} {(h ? "hours" : "minutes")}", "timer", N: h ? t * 60 : t); }
        // sums said aloud
        if ((m = Full("(?:what(?:'s| is|s)|work out|calculate|how much is|solve) (.+)", s)) != null) {
            var e = m[1]; foreach (var (x, y) in ((string, string)[])[("multiplied by", "*"), ("divided by", "/"), ("percent of", "%*"), ("% of", "%*"), ("times", "*"), ("into", "*"), ("plus", "+"), ("minus", "-")]) e = e.Replace(x, y);
            if (Maths.Eval(e.Replace(" ", "")) is { } v) { var r = Maths.Show(v, 4); return new($"{m[1]} is {r}", "answer", r) { Answer = true }; }
        }
        // plain dictation: only "type …" with the cursor in a text field. "Write to Riya that …" needs thinking.
        if ((m = Full("type (?:this |down |out )?[:]?(.+)", raw.Bare())) != null && Full("(?:(?:an?|the|me|my|to|in|into|on|for|something|his|her|their|your)\\b.*|.* (?:in|into|on|to) (?:the |my )?\\S+(?: \\S+)?|.* (?:and|then|aur|phir) (?:then )?(?:press|hit|click|send|submit|enter|bhej|bhejo|search|post|save|(?:run|execute|open|close|copy|read|undo|chalao) (?:it|this|that|the)|run)\\b.*|.* (?:in|into|on|to) (?:the |this |that |my )(?:\\S+ ){0,3}(?:box|field|chat|message|window|page|document|doc|note|notes|cell|line|bar|form|terminal|console|prompt|editor|browser|subject|title|reply|mail|email|file|table)\\b.*|.*\\b(?:do not|don.?t|dont|never|without) (?:\\S+ )?(?:press|hit|click|send|sending|submit|submitting|enter|post|posting|save|saving)\\b.*|[\"“'‘][^\"”]+[\"”'’],? \\S.*)", m[1]) == null) return new("Typed", "type", Full("[\"“]([^\"“”]+)[\"”]", m[1]) is { } q ? q[1] : m[1]);          // where it goes and what must not happen belong to the instruction, not to the text
        if (Phrases.Quick(s) is { } c2 && (s.StartsWith("note ") || !s.Has("\\b(and|then|aur|phir)\\b"))) return c2 with { Say = c2.Say.StartsWith('=') ? c2.Say : "Done" };
        return null;
    }
    /// Pages where c, j and l are the keys of the video.
    public static bool Watches(string url) => Uri.TryCreate(url, UriKind.Absolute, out var u) && u.Host is "www.youtube.com" or "youtube.com" && u.AbsolutePath.Has("^/(watch|live/|embed/)");
    /// Keys that only move the video to another moment or change its speed. That shows in its clock alone, and a clock says nothing about whether a step worked.
    public static bool Winds(string keys) => keys.Has(@"^([jl0-9]|left|right|home|end|shift\+[.,])$");
    const string pc = "(?:the |my |this )?(?:pc|computer|laptop|machine)", noise = "(?:the |my |this |all )?(?:(?:pc|computer|laptop|system)(?:'?s)? )?(?:sound|sounds|audio|volume|speakers?)", rest = "(?: during this| for now| while (?:this|it) (?:runs|downloads|loads|uploads|works))?";
    static readonly string[] few = ["two", "three", "four", "five", "six", "seven", "eight", "nine"];
    /// The sound, the battery, the time, the tabs of the browser and the keys of a video: clear by itself, and answered or done on this PC.
    static Move? Here(string s, World w) {
        string[]? m; Move answer(string x) => new(x, "answer", x) { Answer = true }; var t = w.Clock(); var day = System.Globalization.CultureInfo.InvariantCulture;
        if (Full("what(?:['’]?s| is)? (?:the )?time(?: is it)?|what time is it|(?:tell me|do you know) (?:the time|what time it is)|time kya hua(?: hai)?|kitne baje(?: hain| hai)?", s) != null) return answer("It's " + t.ToString("h:mm tt", day));
        if (Full("(?:what|which) (?:day|date) is (?:it|today)(?: today)?|what(?:['’]?s| is) (?:the (?:day|date)|today['’]?s (?:day|date))(?: today)?|aaj (?:kya|kaun ?sa) (?:din|date|tarikh) hai", s) != null) return answer("It's " + t.ToString("dddd, d MMMM", day));
        if (w.Battery is { } b && Full("battery(?: level| status| percentage)?|how much (?:battery|charge)(?: (?:is|do i have|have i got|is there|does (?:it|this) have))?(?: left)?|what(?:['’]?s| is) (?:the |my )?battery(?: level| at| like)?|battery kitni (?:hai|bachi hai)", s) != null) return answer(b() is { } l ? $"Battery {l.Percent}%" + (l.Charging ? ", charging" : l.Plugged ? ", plugged in" : "") : "This PC has no battery");
        if (Full($"(?:mute|silence) (?:{noise}|{pc}|everything)|(?:turn|switch) off {noise}|(?:turn|switch) {noise} off|sound off|silence it", s) != null) return new("Muted", "mute", "on");
        if (Full($"unmute (?:{noise}|{pc})|(?:turn|switch) {noise} (?:back )?on(?: again)?|(?:turn|switch) (?:back )?on {noise}(?: again)?|sound (?:back )?on(?: again)?", s) != null) return new("Sound is on", "mute", "off");
        if ((m = Full("(?:set |turn |put |change )?(?:the |my )?(volume|sound|brightness)(?: up| down)?(?: to| at)?(?: the)? (half|max|maximum|full|zero)", s) ?? (Full("(half|max|maximum|full) (volume|sound|brightness)", s) is { } h ? ["", h[2], h[1]] : Full($"turn (?:it|(?:the )?volume|(?:the )?sound) (?:all the way|fully) up", s) != null ? ["", "volume", "full"] : null)) != null) { int n = m[2] switch { "half" => 50, "zero" => 0, _ => 100 }; bool light = m[1] == "brightness"; return light && n == 0 ? null : new(light ? $"Brightness {n}%" : $"Volume {n}%", light ? "brightness" : "volume", "set", n); }
        if (Full($"keep (?:{pc}|(?:the |my )?screen) (?:awake|on){rest}|(?:don['’]?t|do not|never) let {pc} (?:go to |fall a)?sleep{rest}|make sure (?:that )?{pc} (?:stays awake|(?:doesn['’]?t|does not) (?:go to |fall a)?sleep){rest}|stay awake", s) != null) return new("Stays awake", "awake", "on");
        if (Full($"(?:let|allow) {pc} (?:to )?(?:go to )?sleep(?: again)?|{pc} (?:can|may) (?:go to )?sleep(?: again)?|stop keeping (?:{pc}|(?:the |my )?screen) awake", s) != null) return new("May sleep again", "awake", "off");
        // Only in a browser: elsewhere ctrl+w closes the whole document. When it would close the last tab too, the window goes, and that is more than was said.
        if (w.Browser && Full("close (?:(?:this|the|the current|my current) )?tab|(?:(?:ye|yeh|is) )?tab (?:band|bandh) (?:karo|kar do)", s) != null) return new("Tab closed", "key", "ctrl+w") { Shows = true };
        if (w.Browser && (m = Full($"close (?:these|those) ({string.Join('|', few)}|[2-9]) tabs", s)) != null) { int n = Array.IndexOf(few, m[1]) is >= 0 and var i ? i + 2 : int.Parse(m[1]); return w.Tabs.Count > n ? new($"{n} tabs closed", "key", "ctrl+w", n) { Shows = true } : null; }
        if (!w.Video) return null;
        if ((m = Full("(?:(?:turn|switch|put) )?(?:(on|off) )?(?:the )?(?:captions?|subtitles?)(?: (on|off))?", s)) != null && !(m[1] != "" && m[2] != "")) { var to = m[1] + m[2]; if (to == "" && s.Contains(' ') || to == "" && w.Captions == null) return null; bool on = to == "" ? w.Captions == false : to == "on"; return w.Captions is not { } now ? null : now == on ? answer(on ? "Captions are on already" : "Captions are off already") : new(on ? "Captions on" : "Captions off", "key", "c"); }
        if ((m = Full("(?:jump|go|skip|move|rewind|fast forward)(?: (back|backwards?|forwards?|ahead|on))?(?: (?:by )?(?:(ten|10|twenty|20|thirty|30) ?(?:seconds|secs|sec|s)|a (?:little|bit|little bit)))", s)) != null) {
            bool wind = s.StartsWith("rewind"), fast = s.StartsWith("fast"); if (m[1] == "" && !wind && !fast || m[1] != "" && (wind && !m[1].StartsWith("back") || fast) || m[2] == "" && s.StartsWith("go ")) return null; bool back = wind || m[1].StartsWith("back"); int n = m[2] switch { "twenty" or "20" => 2, "thirty" or "30" => 3, _ => 1 }; return new($"{n * 10} seconds " + (back ? "back" : "ahead"), "key", back ? "j" : "l", n);
        }
        return null;
    }
    /// "Go to the invoice tab": the number of the one tab in the browser that has these words in its name. Two of them, or none: null. items: what else is on the screen. A tab of the page itself comes first.
    public static int? Tab(string said, World w, IReadOnlyList<Aim.Item>? items) {
        if (w.Tabs.Count < 2 || (Full("(?:go(?: back)? to|switch(?: back)? to|jump to|back to|show(?: me)?|open|take me to|bring up) (?:the |my )?(.+?) tab", Tidy(said)) ?? Full("(.+?)(?: wala| wali)? tab (?:pe jao|par jao|kholo|dikhao)", Tidy(said))) is not { } m) return null;
        var q = Aim.Words(m[1]); if (q is [] or ["the"] or ["my"] or ["a"] || q.Length > 6 || q.Any(x => x is "new" or "next" or "previous" or "last" or "first" or "second" or "third" or "other" or "another" or "this" or "that" or "same" or "right" or "left" or "current" or "private" or "incognito" or "closed" or "old" or "all" || x.All(char.IsDigit))) return null;
        bool within(string n) { var l = Aim.Words(n); return Enumerable.Range(0, Math.Max(0, l.Length - q.Length + 1)).Any(i => l.Skip(i).Take(q.Length).SequenceEqual(q)); }
        var hits = w.Tabs.Where(x => within(x.Name)).ToList(); if (hits.Count != 1) return null; return items?.Any(i => w.Tabs.All(x => x.N != i.N) && !i.Role.StartsWith("text") && i.Role != "taskbar item" && (i.Role == "tab" ? within(i.Name) : Aim.Words(Aim.Head(i.Name)).SequenceEqual(q))) == true ? null : hits[0].N;
    }
    /// Two windows next to each other, one on a half of the screen, only this one, or all of them again. A name that belongs to no open window means something else,
    /// such as milk and eggs on a list, or a picture on a slide. Then this says nothing, and Claude decides.
    static Move? Lay(string s, World w) {
        const string put = "(?:(?:put|place|show|arrange|tile|snap|dock|keep|set|move|open) )?", side = "(left|right)(?: half| side| hand side)?(?: of (?:the|my) screen)?", at = "(?: (?:on|to|at|in))?(?: the)?"; string[]? m; static string Name(string n) => n.Put("^(?:the|my) ", "").Put(" (?:window|app)$", "") is var x && Layouts.This(n) ? "" : x;
        Move? Pair(string a, string b) { string l = Name(a), r = Name(b); if (l == "" && r == "") return null; var o = w.Windows(); int i = -1; if (l != "") { if (Layouts.Pick(l, o) is not { } k) return null; i = k; } return r != "" && Layouts.Pick(r, o, i) == null ? null : new("Side by side", "layout", "sides", Target: l + "\n" + r); }
        if ((m = Full(put + "(.+?) (?:and|with|aur|&) (.+?) (?:side by side|side to side|next to each other|beside each other)", s)) != null) return Pair(m[1], m[2]);
        if ((m = Full($"{put}(.+?){at} {side}(?:,? and|,? aur|,)? (.+?){at} {side}", s)) != null) return m[2] == m[4] ? null : m[2] == "left" ? Pair(m[1], m[3]) : Pair(m[3], m[1]);
        if ((m = Full("(?:(?:put|place|snap|dock) (?:(?:this|it) )?)?(?:(?:on|to|in) )?(?:the )?(left|right) half(?: of (?:the|my) screen)?", s)) != null) return new(Letters.Capital(m[1]) + " half", "window", m[1] + " half");
        // "Move it to the left" is about a shape or a word. This window is only meant when it is called so, or put there.
        if ((m = Full($"(put|place|snap|dock|keep|move|shift) (.+?) (?:on|to|at|in)(?: the)? {side}", s)) != null) { var n = Name(m[2]); bool named = n != "", sure = m[1] is "put" or "place" or "snap" or "dock" or "keep" || m[2] != "this"; return (named ? Layouts.Pick(n, w.Windows()) != null : sure) ? new(Letters.Capital(m[3]) + " half", "window", m[3] + " half", Target: n) : null; }
        if (Full("(?:(?:show|keep) )?only this (?:window|app)|(?:hide|minimi[sz]e) (?:everything|all|all windows|every window) (?:else|(?:but|except) this(?: one| window| app)?)|(?:hide|minimi[sz]e) (?:all )?(?:of )?(?:the |my )?other (?:windows|apps)|sirf (?:ye|yeh|yah) window(?: dikhao| rakho)?", s) != null) return new("Only this window", "layout", "only");
        return w.Hidden && Full("(?:bring|get) (?:everything|(?:all )?(?:of )?(?:the |my )?(?:other )?windows) back|bring back (?:everything|(?:all )?(?:of )?(?:the |my )?(?:other )?windows)|show (?:me )?(?:all )?(?:of )?(?:the |my )(?:other )?windows(?: again)?", s) != null ? new("Windows are back", "layout", "back") : null;
    }
    static Move? Open(string n, World w) {
        var name = n.Bare(); if (name == "" || name.Parts().Length > 4) return null; Move To((string Name, string Target) a, bool exact) => new("Opening " + a.Name, "app", a.Name, Target: a.Target) { Early = exact, Loose = !exact };
        var q = AppNames.Clean(name); bool site = Sites.TryGetValue(name, out var u);
        // "Google" is the site, not Google Chrome: a site with exactly that name comes before an app that only starts with it.
        if (AppNames.Named(name, w.Apps) is { } a && (AppNames.Clean(a.Name) == q || !site && (Letters.Count(name) > 3 || AppNames.Known(name, a.Name))) && w.Allowed(a)) return To(a, AppNames.Clean(a.Name) == q);
        if (site) return Web("Opening " + Letters.Capital(name), u!, early: true);
        // misheard, but only one app sounds like it: "what's up" is WhatsApp
        if (Letters.Count(name) > 3 && Aim.Sound(q) is var o && Letters.Count(o) > 2) { var l = w.Apps.Where(x => AppNames.Clean(x.Name) is var c && Letters.Count(c) > 3 && Aim.Sound(c) == o && AppNames.Far(c, q) < 4).DistinctBy(x => x.Target).ToList(); if (l.Count == 1 && w.Allowed(l[0])) return To(l[0], false); }
        return name.Has(@"^[a-z0-9-]+(\.[a-z0-9-]+)*\.(com|in|org|net|io|ai|dev|co|app|edu|gov)$") ? new("Opening " + name, "web", "https://" + name) : null;
    }
    /// A whole sentence: "open YouTube and search lo-fi", "volume 40 and dark mode". Nil unless every part is known.
    public static List<Move>? All(string raw, World? w = null) {
        if (One(raw, w) is { } a) return a is { Kind: "key", N: > 1 } ? [.. Enumerable.Repeat(a with { N = 0 }, (int)a.N)] : [a]; var s = Tidy(raw);
        if (Full($"(?:open(?: up)?|go to|launch) ({names}) (?:and|then|and then|aur|phir) (search|find|play|look)(?: for| up)? (.+)", s) is { } m && !m[3].StartsWith("out ") && Full(".* (?:and|then|aur|phir) .*", m[3]) == null) return [Search(m[1], m[3]) with { More = m[2] == "play" && plays.Contains(m[1]) }];
        var parts = s.Put(@"\s+(and then|then|and|aur|phir)\s+", "\u0001").Parts('\u0001');
        if (parts.Length is < 2 or > 4 || parts[0].StartsWith("type ")) return null;          // the words to type belong together, with their capitals
        var l = new List<Move>(); foreach (var p in parts) if (One(p, w) is { } x && !(x is { Kind: "key", N: > 1 })) l.Add(x); else return null;
        return l.FindIndex(x => x.More) switch { < 0 => l, 0 => [l[0]], _ => null };
    }
    /// Small things on the side, such as the volume, that touch no window. They can be done while something else is under way, and that goes on.
    public static bool Beside(IReadOnlyList<Move>? l) => l is { Count: > 0 } && l.All(m => m.Kind is "volume" or "brightness" or "mute" or "media" or "timer" or "break" or "note" or "awake" or "dark" or "answer");
    /// Said so far, still talking: the app or site can open already. Returns its name so it isn't opened twice.
    /// Whole: something like "and" follows, so the name is complete.
    public static (string Name, Move Move, bool Whole)? Early(string soFar, World? w = null) {
        string all = Tidy(soFar), first = all.Put(@"\s+(and|then|aur|phir)\b.*$", ""); return One(first, w) is { Early: true } m ? (m.Say, m, first != all) : null;
    }
}
