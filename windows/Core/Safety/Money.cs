// Money: does a button move money although its name doesn't say so? "Confirm", "Next" or "OK" do whatever the page is about, so what stands around them decides.
// It only adds questions to the ones Guard asks anyway. A price alone is no payment: shops are full of them, and there "Next" turns the page.
namespace Blinkline;

static class Money {
    static bool Hit(string p, string s) => Like.Hit(p, s);
    /// Names that say nothing about what they do. firm: they finish something. weak: they are also found under every page, picture and notice.
    const string firm = "confirm|continue|proceed|finish|complete|approve|authori[sz]e|order|book|reserve|renew|activate|redeem|go ahead|save and continue|(?:swipe|slide|drag) to \\w+|जारी रखें|आगे बढ़ें|पुष्टि करें|fortfahren|bestätigen|continuer|confirmer|valider|continuar|confirmar|conferma|продолжить|подтвердить|确认|继续|確認",
        weak = "next|next step|submit|send|ok|okay|done|yes|go|accept|agree|allow|verify|अगला|आगे|ठीक है|हाँ|भेजें|weiter|absenden|fertig|suivant|siguiente|aceptar|avanti|próximo|далее|下一步|提交|次へ";
    const string tail = "(?: (?:now|it|this|details|request|transaction|selection|choice))?";
    static readonly string Any = $"^(?:yes,? )?(?:i )?(?:{firm}|{weak}){tail}(?:,? (?:and|&|\\+) (?:{firm}|{weak}|close|exit|return))*$", Firm = $"(?<![\\p{{L}}\\p{{M}}])(?:{firm})(?![\\p{{L}}\\p{{M}}])";
    /// An amount with a currency, but not nothing: "₹0" stands on what is free.
    const string coin = "[₹$€£¥₩₽₺₫₱฿₪₦₴]|us\\$|rs\\.?|inr|usd|eur|gbp|chf|aed|sar|cad|aud|sgd|jpy|cny|zar|brl|btc|eth|usdt|rupees?|dollars?|euros?|francs?|dirhams?|रुपये|रुपए|रु\\.?", none = "0+(?:[.,]0+)?(?![\\d.,]*\\d)";
    public const string Sum = $"(?<![\\p{{L}}\\d])(?:{coin})\\s?(?!{none})\\d|(?<![\\d.,])(?!{none})\\d[\\d.,]*\\s?(?:{coin})(?![\\p{{L}}\\d])";
    /// The amount in the name of the button itself: "Confirm ₹2,848", "Continue · $20", "Get for $5 a month". Without it nothing but the deed is left. A mug for ₹349 may be a button too, and so may "Under ₹500".
    const string cash = $"(?:(?:{coin})\\s?\\d[\\d.,]*|(?<![\\d.,])\\d[\\d.,]*\\s?(?:{coin})(?![\\p{{L}}\\d]))(?:\\s?(?:/|per |an? )\\s?(?:mo|month|yr|year|week|day|night)(?![\\p{{L}}]))?|[^\\p{{L}}\\p{{M}}\\p{{Sc}}\\d,&+]+|\\b(?:for|with|at|of|only|just|total)\\b";
    static readonly string Deed = $"^(?:yes,? )?(?:i )?(?:{firm}|{weak}|transfer|deposit|add|top ?up|tip|bid|give|get|start|join|unlock|upgrade|support){tail}(?:,? (?:and|&|\\+) (?:{firm}|{weak}|transfer|start|join))*$";
    /// These move money whatever comes behind them: "Send ₹500 to Riya", "Reserve 2 nights · $300". On a link they may be the beginning of a title.
    const string moves = "^(?:confirm|complete|finish|approve|authori[sz]e|order|book|reserve|renew|transfer|send|deposit|withdraw|donate|contribute|pledge|invest|swap|sell|tip|bid|top ?up|add|load|rent|hire)\\b",
        lean = "\\b(?:under|below|above|over|up to|off|more|save[ds]?|discounts?|cashback|cart|bag|basket|shopping|results?|filters?|lists?|wish ?list|favou?rites|compare|history)\\b|\\bfrom (?:just |only )?[^\\p{L}\\s]{0,3}\\d|%";
    /// name: with what stands in brackets, as in "Book 2 seats (₹540)".
    public static bool Named(string name, string role) => role is "button" or "menu item" or "menu button" or "switch" or "slider" or "link" or "" && Like.Swap(name, "^[^\\p{L}\\p{M}\\p{N}\\p{Sc}]+", "").Trim() is var t && Hit(Sum, t) && (Hit(Deed, Like.Swap(t, cash, " ", true).Flat()) || role != "link" && Hit(moves, t) && !Hit(lean, t));
    /// What stands before or behind an amount that is about to be paid.
    const string owed = "(?:grand |order |cart |estimated |final |payment |booking )?total|sub ?total|amount|due|(?:you(?:.ll| will)?|to) (?:pay|send|transfer)|pay(?:able|ment|ing|s)?|transfer(?:ring|s)?|sending|charge[ds]?|fees?|debit(?:ed)?|withdraw(?:al|ing)?|deposit|donat(?:e|ion|ing)|top ?up|recharge|fare|your bid|recipient gets|billed|per (?:month|year|week)|a (?:month|year)|(?:/|per )(?:mo|month|yr|year)|gesamt|summe|betrag|montant|importe|राशि|कुल";
    /// These speak of paying also without an amount. In a line of a page, not in an essay.
    const string pays = "\\byou(?:.ll| will|.re about to| are about to| agree to| authori[sz]e)\\b.{0,60}\\b(?:charged?|billed|pay|transfer|debited?)\\b|\\bwill be (?:charged|billed|debited|deducted|transferred|withdrawn)\\b|\\b(?:card|account|visa|mastercard|rupay|amex|bank)\\b.{0,24}\\bending (?:in|with|on)\\b|\\b(?:confirm|place|by placing|complete) (?:the |your |this )?(?:order|payment|transfer|purchase)\\b|^(?:select (?:a )?)?payment (?:method|option)s?$|^pay (?:with|using|from|by)\\b|^(?:beneficiary|payee|iban|upi id|from account|to account|transfer to|pay to|send money to|(?:enter |transfer |payment )?amount)\\b.{0,40}$";
    /// It is over already, and the button only closes the notice.
    const string over = "\\b(?:payment|transfer|order|purchase|booking|donation|transaction) (?:was |is |has been )?(?:successful|complete[d]?|received|placed|confirmed|sent|failed|declined|cancell?ed)\\b|\\bsuccessfully (?:paid|sent|transferred|ordered|booked)\\b|\\bthank(?:s| you) for (?:your|the) (?:order|payment|purchase|booking|donation)\\b";
    /// The parts of an address and of a title that are a step where money moves. Whole parts only: "/blog/how-to-transfer-money" is something to read.
    const string kind = "new|make|start|fund|funds|money|bank|wire|upi|neft|imps|sepa|own|quick|fast|instant|international|domestic|review|confirm|verify|secure|express|bill|bills|card|order|booking|your|my|the|a|to|and";
    static readonly string step = $"/(?:(?:{kind})[-_]?)*(?:transfers?|payments?|pay|withdraw(?:al)?s?|deposit|donat(?:e|ions?)|top[-_]?up|recharge|remit(?:tance)?|send[-_]?money|send[-_]?funds|place[-_]?order|buy[-_]?now|bid|invest|swap|(?:order|booking|purchase)[-_](?:review|summary|confirm|payment)|(?:review|confirm)[-_](?:order|booking|purchase))(?:[-_](?:{kind}|details?|summary|method|options?|amount|step|form|page|\\d+))*(?:\\.\\w{{2,5}})?(?=/|$)";
    static readonly string named = $"^(?:(?:{kind}) )*(?:checkout|transfers?|payments?|pay|withdraw(?:al)?|deposit|donat(?:e|ion)|top ?up|recharge|send money|place (?:your |the )?order|(?:order|booking|purchase) (?:review|summary)|(?:review|confirm|complete) (?:and pay|(?:your |the )?(?:order|payment|transfer|booking|purchase)))(?: (?:{kind}|details?|summary|method|options?|step \\d+|\\d+ of \\d+))*$";
    /// Steps of a checkout before the money, and lists of what is long paid.
    const string early = "/(?:address(?:es)?|shipping|delivery|contact|information|log-?in|sign-?in|guest|cart|bag|basket)(?:/|$)", past = "/(?:history|past|statements?|receipts?|invoices?|faqs?|about|terms|success|thank-?you|complete)(?:/|$)";
    const string reads = "(?:^|[./])(?:docs?|help|support|blog|news|learn|developers?|guides?|wiki|academy|articles?|stories|story|search|results)(?:[./]|$)";
    /// What stands on a page or a sheet there is somebody's text, and no form.
    const string papers = "^(?:winword|excel|powerpnt|onenote\\w*|notepad\\w*|wordpad|acrobat|acrord32|sumatrapdf|foxit\\w*|soffice\\w*|photos|vlc|microsoft\\.media\\.player|code|cursor|devenv|explorer|mspaint|photoshop|figma|obsidian|spotify)$";
    static readonly string[] sheets = ["docs.google.com", "officeapps.live.com", "sharepoint.com", "onedrive.live.com", "notion.so", "figma.com", "canva.com", "youtube.com"];
    static bool On(Uri? u, string[] l) => u?.Host is { } h && l.Any(x => h == x || h.Closes("." + x));

    /// The way of an address in one form, also behind # and in ?step=.
    static string Way(Uri? u) {
        if (u == null) return ""; var q = string.Concat(u.Query.TrimStart('?').Parts('&').Where(x => Hit("^(?:step|page|view|stage|screen|tab)=\\D", x)).Select(x => "/" + x.Split('=')[1])); var f = u.Fragment.TrimStart('#', '!').Split('?')[0];
        return (u.AbsolutePath.TrimEnd('/') + (f.Length > 0 && !f.Contains('=') ? "/" + f.Trim('/') : "") + q).ToLowerInvariant();
    }
    /// Does this name say nothing about what the button does? Then what stands around it has to be known as it is now.
    public static bool Vague(string name) => Hit(Any, Like.Swap(name, "[\\s→›»>➜➔❯.!…]+$", "").Trim());
    /// Null: nothing there speaks of money. Otherwise the line that does, or "" when it is the address or the title. name: as Guard has it, without shortcuts and signs in front.
    public static string? Moves(string name, string role, string app, string proc, string url, Guard.Near n) {
        if (role is not ("button" or "menu item" or "menu button" or "switch" or "slider" or "link" or "")) return null; var t = Like.Swap(name, "[\\s→›»>➜➔❯.!…]+$", "").Trim(); bool arrow = t == "" && name.Trim() != "", sure = Hit(Firm, t); if (!arrow && !Hit(Any, t)) return null;
        var u = Sure.Web(url); string way = Way(u); bool turns = Hit("^(?:next|continue|अगला|weiter|suivant)\\b", t) || arrow, talk = Guard.Chat(app, url) || Goal.Assistant(app, url), sheet = Hit(papers, proc) || On(u, sheets), soon = turns && Hit(early, way) || turns && Hit(past, way);
        var near = (n.Close + "\n" + (talk || n.Draft is not { } d || d.Len() > 60 ? "" : d) + "\n" + (n.Dialog ? n.Text : "")).Parts('\n').Select(x => x.Trim()).Where(x => x != "").ToArray();
        if (near.Take(4).Any(x => Hit("\\bcookies?\\b", x)) || near.Any(x => Hit(over, x)) && !Hit("^(?:confirm|submit|send|approve|authori[sz]e|proceed)\\b", t)) return null;
        if (talk) { if (Hit("^(?:send|भेजें|absenden)", t)) return null; if (n.Talk is { } said && Asked(said) is { } a && !turns) return a; if (!n.Dialog) return null; near = n.Text.Parts('\n'); }          // in a chat people write about money all the time. A question that is open there is another matter
        var line = near.FirstOrDefault(x => Owed(x)) ?? (near.Any(x => x.Len() < 34 && Hit($"^\\W*(?:{owed})\\W*(?:\\([^)]*\\))?\\W*$", x)) ? near.FirstOrDefault(Bare) : null) ?? near.FirstOrDefault(x => x.Len() < 240 && Hit(pays, x));
        if (!soon && Hit(step, way)) return line ?? ""; if (!sheet && !talk && !soon && !(turns && Hit(reads, u?.Host + way)) && n.Title.Split([" - ", " | ", " – ", " — ", " · ", " • ", ": "], StringSplitOptions.TrimEntries).Any(x => Hit(named, Like.Swap(x, "^\\(\\d+\\) ", "")))) return line ?? "";
        if (sheet || turns && Hit(reads, u?.Host + way)) return null; if (soon) return near.FirstOrDefault(x => x.Len() < 240 && Hit(pays, x));
        return line ?? (sure ? near.Take(8).FirstOrDefault(Bare) : null);
    }
    /// "Total (3 items): ₹2,848". Long lines are sentences in an article.
    static bool Owed(string l) => l.Len() < 90 && l.Parts(' ').Length < 12 && Hit(Sum, l) && Hit($"(?<![\\p{{L}}\\d])(?:{owed})(?![\\p{{L}}\\d])", l) && !Hit("\\b(?:you save|saved|savings? of|income|salary|discount|cashback|free over|orders? (?:over|above))\\b", l);
    /// Nothing but an amount, or hardly more. "From ₹349" and "under ₹500" are what a filter or a shelf says.
    static bool Bare(string l) => l.Len() < 26 && l.Parts(' ').Length < 5 && Hit(Sum, l) && !Hit("\\b(?:from|under|below|above|over|up to|off|save|saved|min|max|budget|income|salary|free|discount|was|mrp)\\b|[-–—].*\\d.*[₹$€£]|^-|%", l);
    /// Another assistant asks at the end whether it should pay. Then a yes there pays. Null: it doesn't ask that.
    public static string? Asked(string talk) {
        var end = talk.TrimEnd().Suf(500); int q = end.LastIndexOf('?'); if (q < 0 || end.Length - q > 200) return null; var last = end[..(q + 1)].Split('\n').Last(x => x.Trim() != "").Trim();
        return Hit("\\b(?:pay|transfer|buy|purchase|order|book|subscribe|donate|charge|checkout|invest|upgrade|renew)\\w*\\b|\\b(?:send|move|wire)\\b.*" + "(?:" + Sum + ")", last) && (Hit(Sum, end) || Hit("\\b(?:pay|purchase|checkout|money)\\b", last)) ? last.Cut(120) : null;
    }
    /// Return in a form presses its main button, whatever that is called. name: the field with the cursor. In some of them it only looks something up.
    public static string? Return(string name, string app, string proc, string url, Guard.Near n) => Hit("\\b(?:search|find|filter|url|address and search|address bar|coupon|promo|voucher|gift|quantity|qty|zip|postal|postcode|pin ?code)\\b|खोज", name) ? null : Moves("next step", "button", app, proc, url, n);
}
