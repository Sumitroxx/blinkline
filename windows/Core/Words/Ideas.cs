// Ideas: three things worth saying now, for the app in front of you. The last one always works without Claude, so it is done at once and uses nothing of your plan.
namespace Blinkline;

public static class Ideas {
    public enum Kind { Other, Browser, Video, Chat, Mail, Text, Sheet, Slides, Code, Files, Music }
    static readonly (Kind, string, string)[] kinds = [          // the program, and in a browser what its address or title says. The first that fits counts
        (Kind.Mail, "outlook|olk|hxoutlook|thunderbird|mailspring", @"mail\.google\.|\bgmail\b|outlook\.(live|office)|\binbox\b"), (Kind.Chat, "whatsapp|whatsapp\\.root|slack|telegram|discord|teams|ms-teams|signal|messenger", @"web\.whatsapp|\bwhatsapp\b|\bslack\b|\btelegram\b|\bdiscord\b|\bmessenger\b|teams\.(live|microsoft)"),
        (Kind.Video, "vlc|mpv|mpc-hc64|video\\.ui|microsoft\\.media\\.player", @"\byoutube\b|\bvimeo\b|\bnetflix\b|\btwitch\b|\bhotstar\b"), (Kind.Music, "spotify|itunes|applemusic|music\\.ui", @"open\.spotify|\bspotify\b|music\.youtube"), (Kind.Sheet, "excel|scalc", @"/spreadsheets/|\bgoogle sheets\b|\bexcel\b"),
        (Kind.Slides, "powerpnt|simpress", @"/presentation/|\bgoogle slides\b|\bpowerpoint\b"), (Kind.Text, "winword|notepad|notepad\\+\\+|wordpad|onenote|obsidian|swriter|notion", @"/document/|\bgoogle docs\b|\bnotion\b"), (Kind.Code, "code|cursor|devenv|windowsterminal|powershell|pwsh|cmd|idea64|pycharm64|sublime_text", ""), (Kind.Files, "explorer", "")];
    /// app: the name of its program, such as msedge. place: its address and title.
    public static Kind Of(string app, string place) {
        bool web = Rx.Hit(@"^(chrome|msedge|firefox|brave|opera|vivaldi|arc|zen|librewolf)$", app); foreach (var (k, apps, sites) in kinds) if (web ? sites != "" && Rx.Hit(sites, place) : Rx.Hit($"^({apps})$", app)) return k; return web ? Kind.Browser : Kind.Other;
    }
    static string[] Fits(Kind k) => k switch {
        Kind.Browser => ["Read this page to me in short", "Show numbers", "Notes left, Edge right"], Kind.Video => ["What is this video about?", "Turn the subtitles on", "What do the comments say?"], Kind.Chat => ["Reply that I'll be late", "What did I miss here?", "Reply that I'll call back tonight"],
        Kind.Mail => ["Sum up this mail in short", "Reply that Friday works for me", "Which mails need an answer?"], Kind.Text => ["Fix the spelling in this text", "Make this paragraph shorter", "Read this back to me"], Kind.Sheet => ["Add up this column", "Which row has the highest number?", "Explain this formula"],
        Kind.Slides => ["What has to be done after this?", "Make this title shorter", "Sum up all the slides"], Kind.Code => ["What does this error mean?", "Explain what I marked", "Sum up what happened here"], Kind.Files => ["Find my newest PDF", "Open my last screenshot", "Which file here is the largest?"],
        Kind.Music => ["Play something calm", "Who sings this?", "Play more like this"], _ => ["What can I do here?", "Explain this window in short", "Find my newest PDF"]
    };
    /// Two that fit the app, another two an hour later, and one that needs no Claude. hour: 0 to 23.
    public static string[] For(Kind kind, bool music, int hour) {
        var l = Fits(kind); int i = Math.Abs(hour) % l.Length; var alone = music || kind == Kind.Music ? hour % 2 == 0 ? "Next song" : "Volume 40" : hour is >= 5 and < 12 ? "What are my reminders today?" : hour is >= 12 and < 18 ? "25 minute timer" : "Remind me at 9 tomorrow to call home";
        return [l[i], l[(i + 1) % l.Length], alone];
    }
}
