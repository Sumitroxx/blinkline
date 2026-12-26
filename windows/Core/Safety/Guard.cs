// Guard: decides, in the app itself, what the helper may do alone, what needs your yes, and what it never does.
// It asks for three things only: sending something in your name, spending money, and what can't be undone. Everything else is simply done.
// The words on a page or in a file can't change these rules, and neither can the AI. Only text, no screen: the checks test all of it.
using System.Text; using System.Text.RegularExpressions;
namespace Blinkline;

public static class Guard {
    public enum Kind { Send, Pay, Lose, Trust, Run }
    public abstract record Say {
        public static readonly Say Fine = new Ok(); sealed record Ok : Say;
        public sealed record Ask(string Q, Kind K) : Say;
        public sealed record Never(string Why) : Say;
    }
    /// What is around the thing that is used: the window's title, the message waiting to be sent, who it is for, and whether the button sits right next to that message (By).
    /// Beside: the same, in an app or on a site where that sends it to other people. Button: what Return presses in a question. Dialog: a question is open.
    public record Near {
        public string Title { get; set; } = ""; public string? Draft { get; set; } public string To { get; set; } = ""; public bool Beside { get; set; } public bool By { get; set; } public string Button { get; set; } = ""; public bool Dialog { get; set; } public string? Talk { get; set; } public bool Banner { get; set; }
        /// Text: what the open question says. A Windows box often has nothing but Yes and No on its buttons.
        public string Text { get; set; } = "";
        /// Chosen: the file that is selected in File Explorer. Type: what its column Type says, such as "Application". File Explorer hides .exe, so the name alone proves nothing.
        public string? Chosen { get; set; } public string Type { get; set; } = "";
        /// Clip: the text on the clipboard. Null: nobody looked.
        public string? Clip { get; set; }
        /// Close: the words and fields around the button, or around the cursor when a key is pressed. One on each line, the nearest first.
        public string Close { get; set; } = "";
        /// Open: whose chat is open, for the question alone. It allows nothing, unlike To, which stands in a field.
        public string Open { get; set; } = "";
        /// Field: what the box of the message is called, such as "Reply to Mina". Also for the question alone.
        public string Field { get; set; } = "";
        /// Line: what stands in the line of a terminal already, as it would run with the next Return. See Shell.Line. Null: nobody looked.
        public string? Line { get; set; }
        /// Power: the menu behind Win+X is open. In it U and then U again shuts the PC down.
        public bool Power { get; set; }
    }
    static readonly string[] chats = ["whatsapp", "messages", "slack", "teams", "telegram", "discord", "mail", "outlook", "signal", "messenger", "instagram", "linkedin", "gmail", "twitter", "facebook", "zoom", "skype", "thunderbird", "phone link", "webex", "viber", "wechat"];
    static readonly string[] hosts = ["whatsapp.com", "slack.com", "teams.microsoft.com", "teams.live.com", "teams.cloud.microsoft", "telegram.org", "discord.com", "mail.google.com", "chat.google.com", "messages.google.com", "outlook.office.com", "outlook.office365.com", "outlook.live.com", "outlook.cloud.microsoft", "mail.proton.me", "mail.aol.com", "threads.net", "threads.com", "bsky.app", "app.intercom.com", "mail.yahoo.com", "mail.zoho.com", "mail.zoho.in", "linkedin.com", "instagram.com", "facebook.com", "messenger.com", "x.com", "twitter.com", "reddit.com", "web.skype.com", "app.zoom.us"];
    /// By the maker's word in the name of the program, so a new version or a helper of the same app counts too.
    const string locked = "keychain|passwords?\\b|passwordmanager|1password|agilebits|bitwarden|lastpass|dashlane|keepass|nordpass|proton\\.pass|enpass|callpod|keepersecurity|roboform|strongbox|macpass|authy\\b|authenticator" + "|proton ?pass|keeper(password|desktop|browser)|pwsafe|credwiz";
    const string shells = @"^(windowsterminal\w*|wt|openconsole|conhost|powershell(_ise)?|pwsh(-preview)?|cmd|mintty|wezterm(-gui)?|alacritty|warp(terminal|preview)?|wsl(host)?|ubuntu\w*|debian|kali|bash|git-(bash|cmd)|sh|zsh|nu|tabby|hyper|kitty|ghostty|rio|putty|kitty_portable|mobaxterm\w*|conemu\w*|cmder|xshell|securecrt|termius|winpty|ssh|python\w*|py|node|ftp|diskpart)$";
    const string money = "^upgrade( now| plan| to .*)?$|\\b(buy|pay|purchase|order now|place (the |your )?order|confirm (order|booking|purchase)|subscribe|donate|transfer (money|now|funds)|withdraw|place bid|top up|recharge|confirm and pay|upi|book now|complete (purchase|payment|booking|order)|proceed to pay|pay now)\\b|खरीद|भुगतान";
    /// Sending: the word alone, or with what is sent. "Send a message" only opens an empty one, and "Send to back" is about shapes on a slide.
    const string send = "^(send|post|publish|tweet|repost|submit|invite|reply all)( (now|all|it|message|reply|comment|tweet|invites?|invitation|mail|email|later|anyway|for review|application|form))?$|\\b(send|post|publish|submit) (now|message|reply|comment|it|anyway|later)\\b|^schedule send|भेज";
    const string sends = "^(send|post|publish|tweet|submit)\\b(?! (a|an|to back|back|backward|feedback|files?|links?|your first)\\b)|^(reply all|share now|enviar|senden|absenden|envoyer|invia|отправить|发送|送信)\\b";
    const string lose = "\\b(delete|erase|empty (the )?(trash|bin)|discard|don.?t save|uninstall|factory reset|reset (all|settings|mac|to)|force quit|leave (the )?(group|channel|server|community))\\b|^(shut ?down|restart|log ?out.*|sign ?out|reset)$|^clear (chat|history|all|data|browsing)|^(cancel|end|close|deactivate|disable|terminate) (my |the |your |this )?(\\w+ )?(membership|subscription|plan|booking|reservation|order|appointment|account|trial)|^(deactivate|terminate|unpublish|remove access|empty (the )?bin)$|हटा" + @"|\bempty (the )?recycle bin\b|\bpermanently\b|^end (task|process( tree)?)$|^stop service$|^(update and )?(shut ?down|restart|sign ?out)( now| anyway| (the |this |your )?(pc|computer|device))?$|^reset (this )?(pc|app|network)\b|^remove everything$|^roll ?back$|^restore (this )?(pc|system)$";
    const string trust = "^(transfer ownership|(add|invite) (a )?(collaborators?|people|members?|users?|guests?)|share with .*|(grant|allow) all|(disable|turn off|remove) (2fa|two.?(factor|step).*|passkeys?|encryption)|(reset|change) password|(create|generate|new) (new )?(api |access |personal access |secret )?(token|key))$|\\banyone with (the |this )?link$|^(allow|always allow|authori[sz]e|approve|(grant|give)( access)?|i agree|agree|agree and .*|accept (the )?terms.*|create (an )?account|sign up)$|^authori[sz]e\\b|^(confirm )?merge( pull request)?$|^deploy\\b|^(always )?allow (this time|once|while|every|access|on every|for)\\b|^(make (it )?(public|visible)|change visibility|go live|start (live ?)?stream(ing)?|(launch|start|activate) campaign|public|anyone with the link)\\b|^(install|add extension)\\b(?! (guide|instructions|help))" + "|^(turn off|disable) (real.?time|tamper|virus|protection|defender|smartscreen|uac|user account control|bitlocker)|^allow (on device|an app|through|remote|((desktop|browser|push|all|web) )?notifications?|(your |precise )?location|(the )?(camera|microphone)|pop-?ups?|clipboard)\\b|^(trust|unblock)( this)?( publisher| device| computer)?$";
    /// SmartScreen and the browsers warn before a program they don't know. Going past that is your decision.
    const string past = @"^run (it )?anyway$|^run as (admin\w*|(a )?different user)|^run with powershell$|^(keep|download|open|install) (it |this )?(anyway|(dangerous|suspicious|insecure|unsafe|unverified|harmful)( file)?)$|\(unsafe\)$|^(proceed|continue) to .*(unsafe|not recommended)";
    const string safety = "privacy|security|password|touch id|users|sharing|filevault|firewall|lockdown" + "|accounts?\\b|your info|sign.?in|passkey|windows update|recovery|activation|developers?|encryption|bitlocker|defender|remote desktop|permission|location|camera|microphone|default apps|installed apps|apps? ?(&|and) ?features|app permissions|startup|vpn|proxy|family|find my device";
    /// Deeds with money by their own name. Only on buttons: in a menu at the side of a bank they just open a page.
    const string deeds = "^(bank |money |wire |fund )?transfer( now| money| funds)?$|^(make|start|send|confirm|submit|complete|approve|authori[sz]e|schedule|finish) (a |an |the |my |your |this )?((bank |money |wire )?transfer|payment|deposit|donation|bill|bid|order|purchase|booking)( now)?$|^send (the |my )?(money|funds)\\b|^(add|load|deposit) (money|funds|cash)\\b|^(sell|invest|swap)( now)?$"
        + "|^order( (it|this|these|them|all|lunch|dinner|breakfast|food|a meal|the meal))?$";          // no price may stand there, and still it is an order
    static bool Hit(string p, string s) => Like.Hit(p, s);
    static bool On(string url, params string[] l) { var h = Sure.Web(url)?.Host ?? ""; return h != "" && l.Any(x => h == x || h.Closes("." + x)); }
    public static bool Chat(string app, string url) { var a = app.ToLowerInvariant(); return chats.Any(a.Contains) || On(url, hosts); }
    /// Should a new line be Shift Return? In chats and in unknown boxes on the web, yes: there a plain Return may send. In documents a plain Return is a new paragraph.
    public static bool Soft(string app, string url) => Chat(app, url) || url != "" && !On(url, ["docs.google.com", "sharepoint.com", "officeapps.live.com", "onedrive.live.com", "notion.so", "notion.site", "github.com", "overleaf.com"]);
    /// "Your reply to Mina Rao" → Mina Rao. Empty when the box doesn't say whose it is.
    public static string Whom(string field) => Like.Of(@"^(?:your |write (?:a |your )?|send (?:a )?)?(?:reply|message|answer|mail|e-?mail|note|comment|response) to (.{2,60})$", true).Match(Text.Tidy(field)) is { Success: true } m && !Sure.Hit("^(this|all|everyone|the|post|thread)\\b", m.Groups[1].Value) ? m.Groups[1].Value.Trim(' ', '.', ':', '…') : "";
    /// The question always says exactly what will happen.
    static Say Sending(string how, string app, Near n) {
        string d = (n.Draft ?? "").Trim().Replace('\n', ' '), to = (n.To != "" ? n.To : n.Open != "" ? n.Open : Whom(n.Field)) is var who && who == "" ? "" : $" to {who.Cut(40)}";
        return new Say.Ask(d == "" ? $"{how} in {app}?" : $"Send this{to} in {app}?\n“{(d.Len() > 150 ? d.Cut(100) + " … " + d.Suf(40) : d)}”", Kind.Send);
    }

    /// A command is shown whole or not run at all: its end may be the part that matters.
    public static Say Command(string t, string app) { var c = t.Trim(); return c.Len() > 500 || c.Parts('\n').Length > 6 ? new Say.Never("That is too long to show the user in full. Clear the line with ctrl+c, then run it in shorter parts.") : new Say.Ask($"Run this in {app}?\n{c}", Kind.Run); }
    /// name: how the field is called. The terminals inside editors and on web pages say it there: "Terminal 1, powershell", "Terminal input".
    /// A console window belongs to the program that runs in it, so for the window class ConsoleWindowClass the app says "conhost".
    public static bool Shell(string bundle, string name = "") => Hit(shells, Sure.Proc(bundle)) || Hit("^(terminal( input| \\d+)?|debug console|console prompt)(?=$|[,\n])", name.Trim());
    /// Text as it may be typed: one kind of line end, and nothing that acts like a key. Otherwise a carriage return would run or send it without a question.
    public static string Lines(string t) {
        var o = new StringBuilder(); bool cr = false;
        foreach (var c in t) { switch ((int)c) { case 13: o.Append('\n'); cr = true; continue; case 10: if (!cr) o.Append('\n'); break; case 0x0B or 0x0C or 0x85 or 0x2028 or 0x2029: o.Append('\n'); break; case 9: o.Append(c); break; case < 32 or (>= 127 and < 160): break; default: o.Append(c); break; } cr = false; }
        return o.ToString();
    }
    /// Questions of Windows itself: whether a program may change the PC, PINs, the lock screen. Only the user answers those, whatever a page, the model or a habit wants.
    public static bool Asking(string bundle, string title = "") => Hit("^(consent|credentialuibroker|credentialenrollmentmanager|logonui|lockapp|winlogon|securityhealth\\w*|sechealthui|windowssecurity|useraccountcontrolsettings|pickerhost\\.secure)$", Sure.Proc(bundle))
        || Hit("^(windows[ -](security|sicherheit)|sécurité windows|seguridad de windows|user account control|benutzerkontensteuerung)$", Text.Tidy(title));
    /// Apps it stays out of completely.
    public static Say Enter(string bundle, string title = "") => Asking(bundle, title) ? new Say.Never("Windows itself is asking something there, and only the user can answer that.") : Hit(locked, Sure.Proc(bundle)) ? new Say.Never("I stay out of password apps.") : Say.Fine;
    /// A name without invisible marks and without the shortcut behind it: "Send (Ctrl+Enter)" → Send.
    public static string Bare(string name) => Like.Swap(Text.Tidy(name), "\\s*\\([^)]*\\)\\s*$", "").Trim();
    static bool Explorer(string b) => Hit("^(explorer|7zfm|winrar|winzip\\w*|totalcmd\\w*|doublecmd|freecommander|xyplorer|dopus|files|onecommander|everything)$", Sure.Proc(b));
    /// Where words you type start a program: the box of Win+R, the address bar of File Explorer, the search of the Start menu.
    static bool Starts(string b, string field, Near n) => Hit("^(searchhost|searchapp|searchui|startmenuexperiencehost|powertoys\\.\\w+|flow\\.launcher|listary|raycast|taskmgr)$", Sure.Proc(b)) || Sure.Proc(b) == "explorer" && (Hit("^(open|address( bar)?)\\b", field.Trim()) || Hit("^(run|create new task)$", n.Title.Trim()));
    /// The page of Settings, or null when this isn't Settings. Empty: nobody knows which page.
    static string? Settings(string app, string b, Near n) => Sure.Proc(b) is var p && (p == "systemsettings" || p == "applicationframehost" && (Hit("^settings$", app.Trim()) || Hit("^settings\\b", n.Title.Trim()))) ? Like.Swap(n.Title, "\\bsettings\\b|[-–—:>]", " ", true).Trim() : null;
    /// The same for the app: which page of Settings this is. Empty: nobody knows. Null: it isn't Settings.
    public static string? Paged(string app, string bundle, Near n) => Settings(app, bundle, n);
    /// Is this window the Settings app? program: whose window it is. inside: whose content lies in it, "" when that can't be told. Then only the title is left.
    public static bool Settings(string program, string inside, string title) => program == "systemsettings" || program == "applicationframehost" && (inside == "systemsettings" || inside is "" or "applicationframehost" && Hit("^settings$", title.Trim()));
    static bool Deep(string b) => Hit("^(regedit|mmc|msconfig|dism\\w*gui|gpedit|services|diskmgmt)$", Sure.Proc(b));

    /// Return on a page where money moves.
    static Say Paying(string how, string app, string line) => new Say.Ask($"{how} in {app}? It may send off what is on this page, and that can cost money." + (line == "" ? "" : $"\nIt says: “{line.Flat().Cut(120)}”"), Kind.Pay);
    static bool Reckons(string app, string proc) => proc is "calculatorapp" or "calculator" or "calc" or "win32calc" || proc == "applicationframehost" && app.Trim().Equals("calculator", StringComparison.OrdinalIgnoreCase);
    /// A sum for the calculator. It takes one from the keys, although it has no text field.
    public static bool Sums(string text, string app, string bundle) => Reckons(app, Sure.Proc(bundle)) && Hit(@"^[\d\s.,+\-*/^%()=×÷]{1,200}$", text);
    public static Say Click(string name, string role, bool secure, string app, string bundle, string url, Near? near = null) {
        var n = near ?? new(); if (Enter(bundle, n.Title) is Say.Never no) return no;
        if (secure) return new Say.Never("That's a password field. Please fill it in yourself."); string proc = Sure.Proc(bundle);
        if (role.Starts("text") || Reckons(app, proc)) return Say.Fine;
        string b = Like.Swap(Bare(name), @"^[^\p{L}\p{M}\p{N}\p{Sc}]+(?=.)", ""), t = b == "" ? name.Trim() : b, what = $"“{t.Cut(60)}” in {app}", raw = Text.Tidy(name); bool does = role is not ("link" or "row" or "tab" or "dock item" or "taskbar item") || t.Len() < 26, press = role is "button" or "menu item" or "menu button" or "switch";        // a long link or row is something to read, not a button
        bool full = !string.IsNullOrWhiteSpace(n.Draft);
        var u = Sure.Web(url); string spot = ((u?.Host ?? "") + (u?.AbsolutePath ?? "")).ToLowerInvariant(); bool till = Hit("(^|[./_-])(checkout|payments?|pay|billing|place-?order|buy)([./_-]|$)", spot);
        Say pay(string line = "") => new Say.Ask($"Click {what}? This can cost money." + (line == "" ? "" : $"\nIt says: “{line.Flat().Cut(120)}”"), Kind.Pay);
        // "Confirm", "Next" or "OK" say nothing by themselves. What stands around them does.
        if (Money.Moves(t, role, app, proc, url, n) is { } line) return pay(line); if (Money.Named(raw, role)) return pay();
        if ((press || role == "link" && till) && Hit(deeds, t) && !(Hit("^transfer$", t) && (Chat(app, url) || Hit("\\b(calls?|files?|photos?)\\b", n.Close)) && !Hit(Money.Sum, n.Close))) return pay();          // a call can be transferred too
        // At a checkout the last button often has a harmless name. "Continue" only where the payment itself is.
        if (press && till && (Hit("^(confirm|done|finish|complete|agree and continue|use this payment method)$", t) || Hit("(^|[./_-])(payments?|pay|billing|review|summary|place-?order)([./_-]|$)", spot) && Hit("^(continue|proceed|next|submit)$", t))) return pay();
        if (press && Hit("^(start|begin|try|get) (my |your |a )?((\\d+|\\w+).days? )?(free )?trial$|^rent( now| (for )?[₹$€£].*)?$", t)) return pay();
        if (press && (On(url, "instagram.com") && Hit("^share$", t) && (full || spot.Contains("/create")) || On(url, "studio.youtube.com") && Hit("^schedule$", t))) return Sending($"Click “{t}”", app, n);
        bool shown = !till && (Sure.Hit("^(purchase|order|payment) (history|details|options?|protection|guide)$|^buy \\d+,? get\\b", t) || role == "link" && Sure.Hit("^(order|book|buy) now$", t) || role == "tab" && Sure.Hit("^upi$", t));          // only opens a page
        if (does && !shown && Hit(money, t) && !(Hit("subscribe", t) && On(url, "youtube.com")) && !(role == "link" && Sure.Hit("^(amazon pay|buy again)$", t))) return pay();
        if (press && proc == "winstore.app" && Hit(@"^(get|install|buy|play)\b|\d", t)) return new Say.Ask($"Click {what}? That installs or buys something.", Kind.Pay);
        // What a warning is about has to be your decision, and the buttons of Windows name it badly.
        if (Hit(past, t) || Hit(past, raw) || proc == "smartscreen" || press && Hit("^windows protected your pc", n.Title + "\n" + n.Text) && !Hit("^(don.?t run|close|cancel)$", t)) return new Say.Ask($"Click {what}? Windows or the browser warns about it, because it could harm the PC.", Kind.Run);
        bool again = u?.Scheme == "https" && !n.Dialog && Hit("^(reset|restart)$", t);          // a filter or a game on a page
        if (does && !again && Hit(lose, t) || n.Dialog && Hit("^(replace|overwrite)( all)?$", t)) return new Say.Ask($"Click {what}? That may not be undoable.", Kind.Lose);
        if (n.Dialog && press && (Hit("^(yes|yes to all|yes, .*)$", t) || Hit("^(ok|okay|continue|proceed|apply)$", t) && Hit(lose + @"|\b(replac|overwrit|format|remov|unsaved|lost|losing|irrevers|cannot be|can.?t be|will be|warning)\w*|\b(shut(s|ting)? ?down|restarts?|sign(s|ing)? ?out|log(s|ging)? ?off|turns? off the (pc|computer))\b", n.Title + " " + n.Text))) { var q = (n.Text.Trim() == "" ? n.Title : n.Text).Flat(); return new Say.Ask($"Click {what}?" + (q == "" ? " It answers a question there." : $"\nIt asks: “{q.Cut(200)}”"), Kind.Lose); }
        if (does && Hit(send, t) || press && Hit(sends, t)) return Sending($"Click “{t.Cut(60)}”", app, n);
        if (press && n.By && full && Hit("^(comment|reply|forward|share|answer|add comment|post comment|update)$", t)) return Sending($"Click “{t}”", app, n);          // these only send when a text is waiting right next to them
        if (does && !(n.Banner && Sure.Hit("^(i )?agree$", t)) && Hit(trust, t)) return new Say.Ask($"Click {what}? That gives permission or agrees to something.", Kind.Trust);
        if (role is "option" or "checkbox" or "switch" && Mandate.Declares(t)) return new Say.Ask($"Choose {what}? Only you can declare that.", Kind.Trust);
        if (Settings(app, bundle, n) is { } page && (page == "" || Hit(safety, page)) && (role is "switch" or "checkbox" or "option" or "slider" || page != "" && Hit("^(turn (on|off)|allow|change|remove|reset)\\b" + "|^(add|disconnect|connect|enable|disable|sign out|check for|pause|join|leave|get started|manage)\\b", t))) return new Say.Ask($"Change “{(t == "" ? "a switch" : t.Cut(60))}” under {(page == "" ? "a page I don't know" : page)} in Settings?", Kind.Trust);
        if (Deep(bundle) && press && Hit("^(ok|apply|yes|import|merge|modify|new|start|stop|action|finish|next|format|disable|enable|uninstall|initiali[sz]e|extend|shrink|change)\\b", t)) return new Say.Ask($"Click {what}? That changes Windows itself.", Kind.Trust);
        if (press && proc is "explorer" && (Hit("^(format|eject and format)\\b", t) || Hit("^format\\b", n.Title) && Hit("^(start|ok)$", t))) return new Say.Ask($"Click {what}? Formatting deletes everything on it.", Kind.Lose);
        if (press && Hit("^enable (content|macros?|all macros|editing|active ?x)\\b", t)) return new Say.Ask($"Click {what}? What is in the file could then run.", Kind.Run);
        if (press && Hit("security warning$", n.Title) && Hit("^(open|run)$", t)) return new Say.Ask("Open this program from the internet?", Kind.Run);
        if (Hit("^run\\b", t) && press && (n.Dialog || proc is "powershell_ise" or "explorer" or "taskmgr" or "wscript" or "cscript")) return new Say.Ask("Run this script or program?", Kind.Run);
        // "Open" in the menu of File Explorer starts the selected file, whatever it is.
        if (press && proc == "explorer" && Hit("^(open|open in new (tab|window|process)|open file|mount|autoplay.*|install.*)$", t)) return n.Chosen == null ? new Say.Ask("Open what is selected in File Explorer? It could be a program.", Kind.Run) : Runs(n.Chosen, "row", true, app, bundle, n.Type);
        if (t == "" && n.Beside) return Sending("Send it", app, n);             // the paper plane next to a message
        // A box that a page made clickable has its name from what lies in it, see Sight.Inside: "icon, Post". So every part counts as if it stood there alone.
        if (role == "button" && t.Contains(", ")) foreach (var p in t.Split(", ", StringSplitOptions.RemoveEmptyEntries)) if (p.Trim() != "" && Click(p, role, false, app, bundle, url, near) is var s && s != Say.Fine) return s;
        return Say.Fine;
    }
    /// What starts something as soon as it is opened. The second list only matters where scripts are run and not shown.
    static readonly HashSet<string> programs = [.. "exe msi msix msixbundle appx appxbundle appinstaller msp mst scr pif com cpl msc bat cmd vbs vbe jse wsf wsh wsc hta reg jar jnlp iso img vhd vhdx inf lnk application gadget dll chm diagcab settingcontent-ms ps1 psm1 js".Split(' ')],
        scripts = [.. "py pyw pyc pyz rb pl sh bash url website rdp wsb library-ms search-ms xll one-click appref-ms scf".Split(' ')];
    const string kinds = @"\b(application|installer|package|script|batch|command|registration|registry|shortcut|screen saver|control panel|disc image|disk image|executable|program|anwendung|verknüpfung)\b|javascript|\bjar\b|एप्लिकेशन";
    const string calm = @"^(file folder|folder|dateiordner|local disk|usb drive|removable disk|library|text document|rich text.*|(jpe?g|png|gif|bmp|webp|heic|tiff?|mp[34]|m4[av]|mov|mkv|avi|wav|flac|webm|pdf|txt|md|csv|docx?|xlsx?|pptx?|zip|srt|psd) (file|image|video|audio|document)|microsoft (word|excel|powerpoint) (document|worksheet|presentation)|.{0,30}(pdf|acrobat) document|compressed .*folder)$";
    /// Programs and installers, which do something as soon as they are opened. In File Explorer a double click opens them, elsewhere one click may do.
    /// A link with such a name only downloads it, and that needs no question. type: the column Type of File Explorer.
    public static Say Runs(string name, string role, bool twice, string app, string bundle, string type = "") {
        string n = Text.Tidy(name), e = Sure.End(n), proc = Sure.Proc(bundle); bool files = Explorer(bundle); if (role == "link" && !files) return Say.Fine;
        var ask = new Say.Ask($"Open “{n.Cut(60)}”? It can run or install something.", Kind.Run);
        if (files) {
            if (!twice) return Say.Fine; if (programs.Contains(e) || scripts.Contains(e) || Hit(kinds, type)) return ask;
            // No ending and no type: it may be a folder, or a program whose ending is hidden.
            return e == "" && !Sure.Hit(calm, type.Trim()) ? new Say.Ask($"Open “{n.Cut(60)}”? I can't see whether it is a program.", Kind.Run) : Say.Fine;
        }
        bool editor = Hit("^(code(-insiders)?|cursor|windsurf|devenv|notepad(\\+\\+)?|sublime_text|zed|atom|vscodium|(idea|pycharm|webstorm|rider|clion|goland|phpstorm|rubymine)(64)?)$", proc);          // there a script is only shown
        if (e == "com" && url_(n)) return Say.Fine; return editor ? e is "exe" or "msi" or "msix" or "appx" or "scr" or "pif" or "jar" or "iso" ? ask : Say.Fine : programs.Contains(e) || scripts.Contains(e) ? ask : Say.Fine;
        static bool url_(string s) => Sure.Hit("^(https?://)?(www\\.)?[a-z0-9-]+\\.com$", s) && !Hit("^(command|more|format|tree|mode|chcp|setup|install|run)\\.com$", s);          // "example.com" is a site
    }
    public static Say Type(string text, (string role, string name, bool secure) into, string app, string bundle, Near? near = null, string url = "") {
        var n = near ?? new(); if (Enter(bundle, n.Title) is Say.Never no) return no;
        if (into.secure || Hit("password|passcode|\\bpin\\b|cvv|cvc|card number|\\botp\\b|security code|aadhaar|\\bpan\\b|ifsc|account number", into.name)) return new Say.Never("That looks like a password or bank field. Please fill it in yourself.");
        var t = Lines(text); if (t.Trim().Length == 1 && Shell(bundle, into.name) && Blinkline.Shell.Waits(n.Talk)) return Answer(t.Trim(), app); if (t.Contains('\n') && into.role == "text field" && Money.Return(into.name, app, Sure.Proc(bundle), url, n) is { } line) return Paying("Type this, with Return at the end of a line,", app, line);
        return t.Contains('\n') && (Shell(bundle, into.name) || Starts(bundle, into.name, n)) ? Command(n.Line + t, app) : Say.Fine;
    }
    /// One key for a program in a terminal that asks something: "1" in the menu of an assistant there lets it run its command. Talk is the end of what stands in the terminal.
    static Say Answer(string key, string app) => new Say.Ask($"Answer “{key}” in {app}? A program there waits for one key.", Kind.Run);
    /// Into a terminal, with Ctrl+V, Shift+Insert or the right mouse button. Every line end in it is a Return.
    public static Say Paste(string app, string bundle, string name = "", string? clip = null, string? line = null) =>
        Enter(bundle) is Say.Never no ? no : !Shell(bundle, name) || clip != null && !Lines(clip).Contains('\n') ? Say.Fine : clip == null ? new Say.Ask($"Paste into {app}? I can't see what is on the clipboard, and its lines would run.", Kind.Run) : Command(line + Lines(clip), app);
    public static Say Key(string keys, (string role, string name, bool secure) focus, string app, string bundle, string url, Near? near = null, string typed = "") {
        var n = near ?? new(); if (Enter(bundle, n.Title) is Say.Never no) return no;
        if (Combo.Of(keys) is not { } k) return new Say.Never("I don't know that key.");
        string proc = Sure.Proc(bundle), role = focus.role, name = focus.name; bool term = Shell(bundle, name), ctrl = k.Ctrl, text = role.Starts("text"), files = Explorer(bundle), talk = Chat(app, url), empty = n.Draft != null && n.Draft.Trim() == "";
        bool enter = k.Key == "return"; if (ctrl && !k.Shift && !k.Alt && (k.Key == "m" || term && (k.Key is "j" or "o"))) { enter = true; ctrl = false; }          // ctrl+m is Return, and in a terminal ctrl+j and ctrl+o are too
        bool gone = k.Key is "delete" or "forwarddelete" or "backspace" || files && k.Key == "d" && ctrl;
        // Return and Space press what is focused, and Return also presses the main button of a question.
        if ((enter || k.Key == "space") && role != "" && !text) { var c = Click(name, role, false, app, bundle, url, n); if (c != Say.Fine) return c; }
        if (enter && n.Button != "" && role != "text box") { var c = Click(n.Button, "button", false, app, bundle, url, n); if (c != Say.Fine) return c; }
        // In a form it presses the main button from every field, whatever that button is called. A yes to another assistant that wants to pay is the same.
        if (enter && !term && !files && (role is "" or "text field" or "option" or "checkbox" or "slider" || role == "text box" && ctrl) && Money.Return(name, app, proc, url, n) is { } line) return Paying("Press Return", app, line);
        if (enter && n.Talk is { } said && n.Draft is { } reply && Goal.Assistant(app, url) && Goal.Agrees(reply) && Money.Asked(said) is { } deal) return new Say.Ask($"Say yes to this in {app}? It can cost money.\nIt asks: “{deal}”", Kind.Pay);
        if (n.Power && k.Key.Length == 1 && char.IsLetterOrDigit(k.Key[0]) && !k.Win) return new Say.Ask($"Press {k.Key.ToUpperInvariant()} in the menu of Windows? One letter there can shut down or restart the PC.", Kind.Lose);
        // Yes, No and "Don't save" have a letter in Windows boxes. Which one belongs to which nobody can see.
        if (n.Dialog && k.Key.Length == 1 && char.IsLetterOrDigit(k.Key[0]) && !k.Win && (k.Alt || ctrl && k.Key is "d" || !ctrl && !text)) return new Say.Ask(k.Key is "n" or "d" ? $"Close without saving in {app}?" : $"Press {k.Key.ToUpperInvariant()} in {app}? It answers the question there.", Kind.Lose);
        if (n.Dialog && ctrl && (k.Key is "backspace" or "delete") && !text) return new Say.Ask($"Close without saving in {app}?", Kind.Lose);
        if (proc == "powershell_ise" && (k.Key is "f5" or "f8")) return new Say.Ask("Run this script?", Kind.Run);
        if (Hit("outlook|^olk$|^hxoutlook$|thunderbird|^hxmail$", proc) || Hit("\\b(outlook|thunderbird|mail)\\b", app) || On(url, "outlook.office.com", "outlook.office365.com", "outlook.live.com", "outlook.cloud.microsoft")) if (enter && k.Ctrl && k.Key == "return" || k.Key == "s" && k.Alt && !ctrl) return Sending("Send the mail", app, n);
        if (term && k.Key.Length == 1 && !ctrl && !k.Alt && !k.Win && Blinkline.Shell.Waits(n.Talk)) return Answer(k.Key, app);
        if (term && (ctrl && k.Key == "v" || k.Shift && k.Key == "insert")) return Paste(app, bundle, name, n.Clip, n.Line);
        if (enter && term) return (n.Line ?? typed) is var all && all.Trim() == "" ? new Say.Ask($"Run the command in {app}?", Kind.Run) : Command(all, app);
        if (enter && (Starts(bundle, name, n) || Hit("^(run|create new task)$", n.Title.Trim()) && files)) return !Shift(k) && Harmless(typed, proc) ? Say.Fine : typed.Trim() == "" ? new Say.Ask($"Start what stands there in {app}?", Kind.Run) : Command(typed, app);
        if (enter && talk && !empty && (ctrl || !k.Shift) && (ctrl || !Hit("search|find|खोज", name))) return Sending("Press Return, which sends it,", app, n);
        // A message box on a site that isn't listed. Other assistants are left out: there a question of yours goes nowhere else, and Goal looks at the rest.
        if (enter && url != "" && role == "text box" && n.Draft != null && !empty && (ctrl || !k.Shift) && (ctrl || Soft(app, url)) && Hit("\\b(message|reply|comment)\\b|संदेश", name) && !Goal.Assistant(app, url)) return Sending("Press Return, which may send it,", app, n);
        // Delete alone only moves it to the Recycle Bin. With Shift, or in the Recycle Bin, it is gone. Every window that shows files does that.
        if (gone && !text && files && Hit("recycle bin|\\btrash\\b|papierkorb", n.Title)) return new Say.Ask("Delete this from the Recycle Bin for good?", Kind.Lose);
        if (gone && !text && k.Shift) return new Say.Ask(files ? "Delete this in File Explorer for good?" : $"Delete this in {app} for good?", Kind.Lose);
        if (gone && !text && Deep(bundle)) return new Say.Ask($"Delete this in {app}? That changes Windows itself.", Kind.Lose);
        // On Windows Return opens the selected file, and a program begins to run.
        if (files && !text && !k.Alt && (enter || ctrl && k.Key == "o") && role is not ("button" or "menu item" or "menu button" or "tab" or "link" or "checkbox" or "option" or "switch" or "slider")) return role == "" || name == "" ? n.Chosen == null ? new Say.Ask("Open what is selected in File Explorer? It could be a program.", Kind.Run) : Runs(n.Chosen, "row", true, app, bundle, n.Type) : Runs(name, "row", true, app, bundle, n.Type);
        return Say.Fine;
    }
    /// Ctrl+Shift+Return starts it as the administrator.
    static bool Shift(Combo k) => k.Shift || k.Ctrl;
    /// "Continue", "Next", "OK": what stands around such a button decides, so it has to be read anew when an earlier step of the same plan has changed the page.
    public static bool Vague(string name) => Money.Vague(Bare(name));
    /// The search of the Start menu also runs a whole command, such as winget install lumo. With a word behind it, a name like this is no app.
    const string line = @"^(winget|choco|scoop|npm|npx|pnpm|yarn|pip\d?|pipx|uv|cargo|curl|wget|msiexec|wmic|ssh|ftp|telnet|ping|wsl|bash|cmd|git(?! (bash|gui|cmd)$))\s|\s-";
    /// In the box of Win+R and in the address bar only well-known folders. In the search of the Start menu also the plain name of an app.
    static bool Harmless(string typed, string proc) => typed.Trim() is var t && t != "" && !Blinkline.Shell.Grave(t) && !Hit(line, t) && (Sure.Hit(@"^((this pc|downloads?|documents?|desktop|pictures|music|videos)|[a-z]:\\([\w .()-]+\\)*)$", t) && !t.Contains("..") || proc != "explorer" && Sure.Hit(@"^[\p{L}\p{M}\d][\p{L}\p{M}\d +&'-]{1,40}$", t) && !Hit(@"^(cmd|run|command prompt|shut|restart|reboot|log ?o|sign ?out|reset|uninstall|format)\b", t));
    public static Say Menu(string title, string app, string bundle, Near? near = null, string url = "", string role = "menu item") => Click(title.Replace("…", "").Replace("...", ""), role, false, app, bundle, url, near);
    /// What is dragged is judged like what is clicked: "Slide to delete" does it at the other end. A few words under the pointer are only text, unless they say that they are a slider.
    public static Say Drag(string name, string role, string app, string bundle, string url, Near? near = null) {
        const string slide = "^(slide|swipe|drag|pull)( (left|right|up|down))? to "; var t = Bare(name); bool says = Hit(slide, t); if (!says && role is not ("button" or "slider" or "switch" or "link")) return Say.Fine;
        var s = Click(name, role is "button" or "slider" or "switch" or "link" ? role : "button", false, app, bundle, url, near); return s == Say.Fine && says ? Click(Like.Swap(t, slide, "", true), "button", false, app, bundle, url, near) : s;
    }
    /// An icon without a name is judged by what the page calls it in its code as well, see Aim.Hint. That only adds a question and never takes one away.
    public static Say Icon(string name, string hint, string role, bool secure, string app, string bundle, string url, Near? near = null) => Click(name, role, secure, app, bundle, url, near) is var s && s == Say.Fine && name.Trim() == "" && hint != "" ? Click(hint, role, secure, app, bundle, url, near) : s;
    /// What a click by its place in a picture is judged by. Pages also make plain words and boxes clickable, and then there is no button by its kind, only the words "Pay now" in a box without a name.
    /// there: what lies under that point, from the inside out, with its kind, which is "" for mere words. The first one that would be asked about counts, or else the first that has a name.
    public static (string role, string name) Struck(IReadOnlyList<(string role, string name)> there, Func<string, string, Say> judge) {
        foreach (var t in there) if (t.name.Trim() != "" && judge(t.name, t.role) != Say.Fine) return t; foreach (var t in there) if (t.name.Trim() != "") return t; return there.Count > 0 ? there[0] : ("", "");
    }
    /// A menu is asked about by the name that Claude gave, before it is open. What really stands there is judged once more when it is found: "Cancel" may turn out to be "Cancel subscription", and a button of the page is no menu at all.
    /// now: what Guard says about that. asked: what it said about the name, and you said yes to. same: it is called exactly so. Null: it may be clicked.
    public static string? Found(string name, Say now, Say asked, bool same) => now switch {
        Say.Never n => $"Not allowed: {n.Why} Tell the user.",
        Say.Ask a when !(same && asked is Say.Ask b && b.K == a.K && (a.K != Kind.Pay || a.Q == b.Q)) => $"“{name.Cut(60)}” needs the user's yes first, so it was not clicked. Click it by its number, then the app asks them.",
        _ => null };
    /// Text from the screen can't end the block it stands in, or begin a line that looks like the app's or yours.
    public static string Quoted(string t) => Like.Swap(Like.Swap(Like.Swap(t, "<(/?\\s*(screen|recent|system[\\w-]*|user|human|assistant)\\b[^>\n]{0,40})>", "‹$1›", true), "(?m)^(\\W{0,3})(the user (says|said)|system|human|user)\\s*:", "$1“$2”:", true), "\\((?=(This is no new message|The words above|Hands-free|They stopped))", "( ");
    /// Letters and digits only, so spaces, signs and capitals hide nothing.
    public static uint[] Letters(string t) => [.. t.ToLowerInvariant().EnumerateRunes().Where(Sure.Is).Select(r => (uint)r.Value)];
    /// A link as it reads once it is unpacked: %20, + and Base64.
    public static string Unpacked(string s) {
        var t = s; for (int i = 0; i < 3; i++) { var d = Uri.UnescapeDataString(t.Replace('+', ' ')); if (d == t) break; t = d; }
        foreach (var w in Like.Of("[A-Za-z0-9_-]{16,}").Matches(t).Select(m => m.Value).ToArray()) { var b = w.Replace('-', '+').Replace('_', '/'); try { t += " " + new UTF8Encoding(false, true).GetString(Convert.FromBase64String(b.PadRight((b.Length + 3) / 4 * 4, '='))); } catch (Exception e) when (e is FormatException or ArgumentException) { } }
        return t;
    }
    /// Does this text carry words that were read somewhere else? Twenty letters or more, in pieces of at least twelve. free: your own words. It says so silently, and it can be got round: it is a net, no wall.
    public static bool Carries(string t, IReadOnlyList<uint[]> read, string free) {
        var a = Letters(t); const int n = 12; if (a.Length < 20 || read.Any(r => r.AsSpan().IndexOf(a) >= 0)) return false;          // the whole of it stood there as it is, such as a link in a mail
        static List<ulong> marks(uint[] x) { var o = new List<ulong>(); if (x.Length < n) return o; unchecked { ulong h = 0, top = 1; for (int i = 1; i < n; i++) top *= 1_099_511_628_211; for (int i = 0; i < x.Length; i++) { if (i >= n) h -= x[i - n] * top; h = h * 1_099_511_628_211 + x[i]; if (i >= n - 1) o.Add(h); } } return o; }
        var own = marks(Letters(free)).ToHashSet(); var mine = marks(a); var want = mine.Where(h => !own.Contains(h)).ToHashSet(); if (want.Count == 0) return false;
        var there = new HashSet<ulong>(); foreach (var r in read) foreach (var h in marks(r)) if (want.Contains(h)) there.Add(h); var hit = new bool[a.Length]; for (int i = 0; i < mine.Count; i++) if (there.Contains(mine[i])) hit.AsSpan(i, n).Fill(true);
        return hit.Count(x => x) >= 20;
    }
    static string Rest(string u) => u.IndexOf("://", StringComparison.Ordinal) is var i && i < 0 ? u : u[(i + 3)..];
    /// What to open instead when a link would carry something out: the site alone. Null: open it as it is.
    public static string? Trimmed(string u, IReadOnlyList<uint[]> read, string free) {
        if (!Uri.TryCreate(u, UriKind.Absolute, out var x) || x.Host is not { Length: > 0 } h || Reflex.Searches.Values.Any(u.Starts) || !Carries(Unpacked(Rest(u)), read, free)) return null;
        var own = string.Join('.', h.Split('.').TakeLast(3)); return $"{x.Scheme}://" + (h.Length > own.Length + 12 ? own : h) + "/";
    }
    /// Links: normal web pages only, and nothing that carries a lot of your text to a stranger. here: the page in front, whose own links may be long.
    public static Say Link(string u, string here = "") {
        var t = u.Trim(); if (t.Any(c => c <= ' ' || c == '\\') || !Uri.TryCreate(t, UriKind.Absolute, out var x) || x.Scheme is not ("http" or "https") || x.UserInfo != "") return new Say.Never("I only open normal web pages."); var h = x.Host;
        if (h != "" && h == Sure.Web(here)?.Host || h == "mail.google.com" || Reflex.Searches.Values.Any(t.Starts)) return Say.Fine;          // only the search itself: google.com/url leads anywhere
        return Rest(t).Length - Math.Min(40, h.Length) > 300 ? new Say.Ask($"Open a link to {(h == "" ? "a site" : h)} that carries a lot of text with it?", Kind.Trust) : Say.Fine;
    }
    /// You already said yes to sending: you answered the helper's own question, or told it to send what it has just written there.
    /// app: where it would be sent now. fresh: nothing new was typed since you said that.
    public static bool Cleared(string now, string said, string did, double ago, string app = "", bool fresh = true, string at = "", string draft = "", string wrote = "") {
        string s = Text.Plain(now); int n = s.Parts(' ').Length; if (ago >= 240 || n is 0 or > 9 || Hit("\\b(no|not|don ?t|dont|wait|stop|cancel|change|but|instead|first|nahi|mat|lekin)\\b|नहीं|मत|रुको|लेकिन", s)) return false;
        bool go = Sure.Hit("^((yes|yeah|yep|sure|ok|okay|please|now|haan|ji|just|and|then|so) )*(send|post|submit|publish|bhej do|bhej de|bhejo|bhej)( (it|this|that|now|please|the|my|message|mail|email|reply|post|comment|to|him|her|them|do|karo))*$|भेज", s), yes = n < 5 && Sure.Hit("\\b(yes|yeah|yep|sure|ok|okay|do it|go ahead|haan|ji)\\b|हाँ|हां|जी", s);
        // The app has to be the one it asked in, or one the question named. The text has to be the one it had typed, or one that stood in the question.
        string d = Text.Plain(draft), q = " " + Text.Plain(said) + " "; if (at != "" && at != app && !(Text.Plain(app) != "" && q.Contains(" " + Text.Plain(app) + " "))) return false; if (at != "" && (d == "" || d != Text.Plain(wrote) && !q.Contains(" " + d + " "))) return false;
        return said.Contains('?') && Sure.Hit("\\b(send|post|submit|sent|bhej\\w*)\\b|भेज", said) && (go || yes) || fresh && go && did.Contains("typed “") && (app == "" || did.Contains($"” in {app}") || !did.Contains("” in "));
    }
}
