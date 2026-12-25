// Goal: a task that goes on by itself until it is finished, such as getting another chat to do a job.
// Claude does the steps. This decides when it goes on, when it has to stop, and what it may not say yes to while you aren't talking to it.
// Only calculations, no screen: the self test checks all of it.
import Foundation

struct Goal: Equatable {
    /// working: it is busy with it. waiting: it watches a window for something. held: only you can go on, with an answer or with "go on".
    enum Phase: Equatable { case working, waiting, held }
    /// Why it goes on. came: what it waited for is there. late: it never came. closed: the window is gone. broke: the connection or an answer failed.
    /// unfinished: it ended its turn too early. aside: you asked for something else in between. asked: you said "go on".
    enum Why: Equatable { case came, late, closed, broke, unfinished, aside, asked }
    enum Next: Equatable { case go(String), stop(String) }
    static let tries = 3, nudges = 3, most = 30, hours = 6.0          // failed tries, turns that ended early in a row, rounds, and how long in all

    let id: UUID, ask: String, until: String, begun: Date
    var phase = Phase.working, fails = 0, idle = 0, rounds = 0, doubted = false
    var place = "", words = "", then = ""                    // what it waits for, and what comes after that
    private(set) var story: [String] = []                    // what happened so far, for a connection that knows nothing of it
    init(_ ask: String, until: String, at: Date = Date()) { id = UUID(); self.ask = String(ask.prefix(600)); self.until = String(until.prefix(300)); begun = at }

    mutating func tell(_ s: String) {
        let t = s.split(whereSeparator: \.isWhitespace).joined(separator: " "); guard t.count > 1, story.last != t else { return }; story.append(String(t.prefix(240))); if story.count > 8 { story.removeFirst() }
    }
    mutating func wait(_ app: String, _ w: String, then t: String) { phase = .waiting; place = app; words = w; then = String(t.prefix(400)) }
    /// One way didn't work. Nil: it may try another. Otherwise why it stops.
    mutating func failed(_ why: String) -> String? { fails += 1; tell("Try \(fails) failed: " + why); return fails >= Goal.tries ? "\(Goal.tries) tries failed" : nil }

    /// Goes on, or stops for good. The limits are here and not with Claude, so no page and no model can lift them.
    mutating func next(_ why: Why, now: Date = Date()) -> Next {
        if why == .asked { fails = 0; idle = 0 }                          // you said so yourself
        if why == .came { idle = 0 }
        let bad: String? = switch why { case .late: "“\(words)” never came in \(place)"; case .closed: "the window of \(place) was closed"; case .broke: "the connection broke off"; default: nil }
        if let bad, let s = failed(bad) { return .stop(s) }
        if why == .unfinished { idle += 1; if idle >= Goal.nudges { return .stop("It got no further") } }
        rounds += 1; if rounds > Goal.most { return .stop("\(Goal.most) rounds were not enough") }
        if now.timeIntervalSince(begun) > Goal.hours * 3600, why != .asked { return .stop("It took over \(Int(Goal.hours)) hours") }
        phase = .working
        let what = switch why {
        case .came: "What you waited for in \(place) has happened. Now: \(then)"
        case .late, .closed: "It didn't work out: \(bad ?? ""). Look what is going on and take another way."
        case .broke: "The connection broke off. Look how far it got, and don't do again what is already done."
        case .unfinished: "You ended your turn, but the task is still open. If it is finished, call goal with action finished. If you wait for something, call when with then. If only the user can go on, ask one short question. Otherwise do the next step now."
        case .aside: "The user asked for something else in between, and that is over. Go on with the task."
        case .asked: "The user said to go on. A yes to a question is still needed when the app asks for it."
        }
        return .go("(This is no new message from the user. You are going on by yourself with their task.)\nThe task, in their words: “\(ask)”\nFinished when: \(until)\n" + (story.isEmpty ? "" : "So far:\n" + story.map { "- " + $0 }.joined(separator: "\n") + "\n") + what)
    }
    /// The line on the Helper page.
    var label: String { let s: String = switch phase { case .waiting: "Waiting for “\(words)” in \(place)"; case .held: "Needs you"; case .working: "Working on it" }; return s + ": " + ask.prefix(120) }
    /// For a request of yours that comes in between.
    var open: String { "(Another task of theirs is still open: “\(ask.prefix(200))”. " + (phase == .waiting ? "It waits for “\(words)” in \(place) and goes on by itself. " : "It waits for the user. ") + "If this message belongs to it, call goal with action resume first. Otherwise leave it alone.) " }

    // MARK: what you say about it

    enum Word { case on, off }
    static func word(_ t: String) -> Word? {
        let p = t.lowercased().components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).inverted).filter { !$0.isEmpty }.joined(separator: " ")
        func hit(_ r: String) -> Bool { (p as NSString).range(of: "^(please |ok |okay |hey |now )*(\(r))( please| now)*$", options: .regularExpression).location != NSNotFound }
        if hit("stop|(stop|cancel|end|forget|leave|drop)( doing)? (it|that|this|(the|that|this|my) (task|job)|everything)|stop (watching|waiting|working)( .{1,30})?|never ?mind|ruko|ruk jao|bas|bas karo|रुको|रुक जाओ|बस|बस करो") { return .off }
        if hit("go on|continue|carry on|keep going|resume|(continue|resume|go on with|carry on with|finish) (it|that|(the|that|my) (task|job))|aage badho|jaari rakho") { return .on }; return nil
    }

    // MARK: what it doesn't agree to by itself

    private static func hit(_ p: String, _ s: String) -> Bool { (s as NSString).range(of: p, options: [.regularExpression, .caseInsensitive]).location != NSNotFound }
    /// Other assistants do things when they are told yes. So a yes there counts like the thing itself.
    static func assistant(_ app: String, _ url: String) -> Bool {
        let h = (URL(string: url)?.host ?? "").lowercased(); return hit("\\b(claude|chatgpt|codex|cursor|copilot|gemini|perplexity)\\b", app) || ["claude.ai", "chatgpt.com", "gemini.google.com", "copilot.microsoft.com", "perplexity.ai"].contains { h == $0 || h.hasSuffix("." + $0) }
    }
    /// Does this answer agree to something, or order something that can't be taken back?
    static func agrees(_ t: String) -> Bool {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return hit("^(y|yes|yeah|yep|yup|ok|okay|sure|fine|approved?|agreed?|go( ahead)?|proceed|confirm(ed)?|do it|lgtm|haan|ha|theek hai|\\d{1,2}|option \\w+)\\b|^(हाँ|हां|जी|ठीक है)", s)
            || hit("\\b(go ahead|go live|you (can|may)|approved?|allow(ed)?|permission|publish|push|merge|deploy|release|make .{0,24}public|delete|erase|wipe|overwrite|rm -|reset --hard|rewrite (the )?history|send (it|the|this|that|them|him|her)|e-?mail (it|them|him|her)|submit|pay|buy|purchase|order|subscribe|install|sudo)\\b|हटा|भेज|भुगतान", s)
    }
    /// While it goes on by itself, this is what needs your yes on top of everything Guard asks for. It can only add questions, never take one away.
    /// step: click, key or menu. label: the button or the keys. draft: the text that is waiting to be sent.
    static func asks(_ step: String, _ label: String, draft: String, app: String, url: String) -> String? {
        let ai = assistant(app, url), d = draft.split(whereSeparator: \.isWhitespace).joined(separator: " "), l = label.trimmingCharacters(in: .whitespaces).lowercased(), short = d.count > 150 ? d.prefix(100) + " … " + d.suffix(40) : d[...]
        if step == "key" {
            guard ai else { return nil }; let k = l.replacingOccurrences(of: " ", with: "").split(separator: "+").map(String.init), last = k.last ?? ""
            if ["return", "enter"].contains(last), k.count == 1 || !k.contains("shift") || k.contains("cmd") || k.contains("command") { return d.isEmpty ? "Press \(label) in \(app)?" : agrees(d) ? "Answer this in \(app)?\n“\(short)”" : nil }
            return k.count == 1 && last.count == 1 && (last == "y" || last.first?.isNumber == true) ? "Press \(label) in \(app)?" : nil          // the short way to answer a question there
        }
        guard step == "click" || step == "menu" else { return nil }
        if hit("^(yes\\b.*|confirm\\b.*|proceed\\b.*)$", l) || ai && hit("^(\\d{1,2}[.):]? .*|approve.*|accept.*|allow.*|always.*|run.*|push.*|publish.*|deploy.*|merge.*|commit.*|create (pr|pull request|repo).*|submit.*|ok|okay|delete.*|discard.*)$", l) { return "Click “\(label.prefix(60))” in \(app)?" }
        return nil
    }
}
