// OpenChat: whose chat is open in a chat app, read from what stands above its message box. Before something is typed or sent there, it has to be the one that was just clicked.
// It only says what it can really see. Where an app shows nothing of this, it says nothing, and everything goes on as before.
namespace Blinkline;

public static class OpenChat {
    /// Something on the screen: its role ("" for plain words), its name, and where it is, in percent of the window: the middle, the height, and its left edge.
    public readonly record struct Bit(string Role, string Name, double X, double Y, double Left);
    /// Chats only. In a mail program a click on a row opens a letter, and who gets the answer stands in its field To.
    public static bool In(string app, string url) => Guard.Chat(app, url) && !Rx.Hit(@"\b(mail|outlook|gmail|thunderbird)\b", app) && !Rx.Hit(@"^(https?://)?(mail|outlook)\.", url);
    static string Same(string s) => Text.Clean(s.TrimEnd('…', '.', ' '));
    /// What a row in the list says besides the name.
    const string besides = @"^(\d+ )?(new |unread |missed )?(messages?|unread|calls?|mentions?|notifications?)$|^\d+ unread.*|^(pinned|muted|archived|selected|available|away|busy|offline|online|active|draft|chat|group chat|direct message|today|yesterday)$|^\d{1,2}[:.]\d\d( ?[ap]m)?$|^\d{1,2}[/.]\d{1,2}[/.]\d{2,4}$";
    /// The person or the group a row or a headline is about: "Riya Sen, are we still on for six?, 10:02 AM" → Riya Sen.
    public static string Who(string name) {
        foreach (var p in Text.Tidy(name).Split([", ", " · ", " • ", " | ", ": ", "\n", ","], StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries)) if (!p.Is(besides) && Rx.Swap(p, @"\s*\((?:\d+|you|direct message|channel|private channel|group|\d+ .*)\)\s*$|^\(\d+\)\s*", "", true).Trim() is { Length: > 0 } n) return n; return "";
    }
    static bool Is(this string s, string p) => Rx.Hit(p, s);
    /// Buttons and notes beside the name.
    const string beside = @"^((start |join |make )?(a )?(video|voice|audio|group)? ?(calls?|meeting|huddle).*|search.*|find.*|menu|more.*|.*(info|details|options|settings|menu)|close.*|minimi[sz]e.*|maximi[sz]e.*|restore.*|back|forward|profile.*|open .*|view .*|show .*|online|offline|last seen.*|active .*|typing.*|click here.*|tap .*|add .*|share.*|new .*|help|history|home|files?|shared|messages?|pins?|pinned.*|canvas|bookmarks?|members?|\d+.*|chats?|calls|status|channels|whatsapp|telegram|slack|discord|signal|messenger|teams)$";
    static Bit? Box(IReadOnlyList<Bit> l) => l.Where(b => b.Role.StartsWith("text") && b.Y > 40 && !b.Name.Is("search|find|filter")).OrderByDescending(b => b.Name.Is("message|type|write|reply|संदेश") ? 1 : 0).ThenByDescending(b => b.Y).Select(b => (Bit?)b).FirstOrDefault();
    /// What stands above the message box, at the top of the window.
    static List<string> Heads(IReadOnlyList<Bit> l) => Box(l) is not { } box ? [] : [.. l.Where(b => b.Y < 16 && b.Left > box.Left - 4 && !b.Role.StartsWith("text") && b.Name.Length > 0 && !b.Name.Contains("this whole window")).OrderBy(b => b.Y).ThenBy(b => b.X).Select(b => Who(b.Name)).Where(n => n.Length > 1 && !n.Is(beside)).Distinct()];
    static List<string> People(IReadOnlyList<Bit> l) => Box(l) is not { } box ? [] : [.. l.Where(b => b.Role is "row" or "link" or "tab" or "option" or "button" && b.Left < box.Left - 4).Select(b => Who(b.Name)).Where(n => n.Length > 1)];
    /// "Message to Riya Sen", "Message #general" and "Type to Riya Sen" name the chat themselves.
    static string Told(string box) => Letters.Full(@"(?:message|write|type|reply|send)(?: a message)? (?:to |in )?[@#]?(.{2,60})", box.Trim().ToLowerInvariant()) is { } m && !m[1].Is("^(a |your |here|something|message|ines?$)|messages?$") ? box.Trim()[^m[1].Length..].Trim() : "";
    /// Whose chat is open. Null: it can't be told for certain. A headline only counts when the list at the side knows the same name.
    public static string? Name(IReadOnlyList<Bit> l) {
        if (Box(l) is not { } box) return null; if (Told(box.Name) is { Length: > 0 } t) return t; var people = People(l).Select(Same).ToHashSet(); return Heads(l).FirstOrDefault(h => people.Contains(Same(h)));
    }
    /// What the headlines say now, to see later whether they changed.
    public static string Sign(IReadOnlyList<Bit> l) => string.Join("|", Heads(l));
    /// Is the chat open that was clicked? Null: nobody can tell. clicked: the name of the row. was: the headlines before the click.
    public static bool? Opened(string clicked, string was, IReadOnlyList<Bit> l, string title = "") {
        var who = Who(clicked); if (Text.Plain(who).Length < 2 || Box(l) is not { } box) return null;
        // Riya was clicked, and the chat with Riya Sen is open. Both stand in the list, so they are two people, although one name is in the other.
        if (!who.EndsWith('…') && !who.EndsWith("...") && Name(l) is { } open && Same(open) != Same(who) && People(l).Select(Same).ToHashSet() is var both && both.Contains(Same(open)) && both.Contains(Same(who))) return false; bool says(string s) => (" " + Text.Plain(s) + " ").Contains(" " + Text.Plain(who.TrimEnd('…')) + " ");
        if (l.Any(b => b.Y < 16 && b.Left > box.Left - 4 && !b.Role.StartsWith("text") && says(b.Name)) || says(box.Name) || says(title)) return true; if (Name(l) != null) return false; var now = Sign(l); return now.Length > 0 && now == was ? false : null;
    }
    public const string Unsure = "Nobody can tell from here whose chat is open now, so nothing was sent yet. Look at it, and send it if it is the right one.";
    /// The same, for the sentence that stops a plan: whose chat is open instead. Null: all is well, or nobody knows.
    public static string? Other(string clicked, string was, IReadOnlyList<Bit> l, string title = "") => Opened(clicked, was, l, title) == false ? Name(l) ?? Heads(l)[0] : null;
}
/// Waiting after a click that brings other words into the same window, such as another chat. There is no address that would change, so the words themselves tell.
/// It is over as soon as they have changed and come to rest. When nothing changes it costs only a moment. A chat that is known to be another one gets the whole time.
public sealed class Turning(string was, double notice = .4, double most = 1.5, double rest = .16) {
    string last = was; double moved = -1;
    /// now: what the window says. there: see OpenChat.Opened. at: seconds since the click.
    public bool Over(string now, bool? there, double at) {
        if (now != last) { last = now; moved = at; } if (at >= most) return true; if (moved < 0) return there == true || there == null && at >= notice; return there != false && at - moved >= rest;
    }
}
