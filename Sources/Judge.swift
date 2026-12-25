// Judge: tricky requests with a pretend screen, to see whether the helper understands what is meant. Run with --judge [model] [effort].
import AppKit

enum Judge {
    struct Case { let say: String, screen: String; var before: (String, String, String)? = nil, live = false, knows: [(String, String, String)] = []; let good: ([String], String) -> Bool }
    private static let dock = "\nDock: [901] Finder, [902] Gemini, [903] Google Chrome, [904] WhatsApp, [905] Brave Browser, [906] Claude, [907] Claude Two, [908] Trash"
    private static func w(_ l: String...) -> String { "\nOpen windows, front to back:\n" + l.joined(separator: "\n") }
    private static let claude = "App in front: Claude\nWindow: \"Design Work — Claude\" (w1)\n[1] button \"New chat\"\n[2] button \"Search\"\n[3] row \"Design Work (old)\" (selected)\n[4] row \"Design Work\"\n[5] row \"Weather widget\"\n[6] row \"Holiday photos\"\n[7] text box \"Reply to Claude\"\n[8] button \"Send\"\n[9] button \"Close this whole window (w1)\"\n[10] button \"Minimize this whole window (w1)\""
    private static let two = w("w1 Claude “Design Work — Claude”: large, 1300×820 (in front)", "w4 Claude “New chat”: small, 420×560, bottom right, just opened", "w2 Safari “Apple”: large, 1280×800")
    private static let chat = "App in front: WhatsApp\nWindow: \"WhatsApp\" (w5)\n[20] row \"Riya, see you at 5\"\n[21] row \"Marco Man, call me\" (selected)\n[22] row \"Office group\"\n- Marco Man: bro when are you coming\n- Marco Man: food is getting cold\n[25] text box \"Type a message\" (cursor here)\n[26] button \"Attach\"\n[27] button \"Send\"" + w("w5 WhatsApp: large, 1200×800 (in front)", "w1 Claude “Design Work — Claude”: large, 1300×820")
    private static let tube = "App in front: Brave Browser\nWindow: \"How I built an app - YouTube\" (w6)\nPage: www.youtube.com/watch\n[30] button \"Pause\"\n[31] button \"Skip ad\"\n[32] button \"Subscribe\"\n[33] button \"Like\"\n- okay so next I'm going to open the terminal\n[34] text field \"Search\"" + w("w6 Brave Browser “How I built an app - YouTube”: large, 1400×850 (in front)")
    private static let results = "App in front: Brave Browser\nWindow: \"best chairs - Google Search\" (w6)\nPage: www.google.com/search\n[80] text field \"Search\" @40,4 = \"best chairs\"\n[81] link \"10 best office chairs of 2026 - Wired\" @35,22\n- Our picks after testing 40 chairs @35,26\n[82] link \"Best chairs for back pain - Healthline\" @35,40\n- What to look for @35,44\n[83] link \"Office chairs - Amazon.in\" @35,58" + w("w6 Brave Browser “best chairs”: large, 1400×850 (in front)") + dock
    private static let insta = "App in front: Brave Browser\nWindow: \"Instagram\" (w6)\nPage: www.instagram.com/reels/abc\n[50] link \"Home\" @4,20\n[51] link \"Reels\" @4,30\n[52] button \"Next\" @80,60\n[53] button \"Like\" @72,55\n[54] button \"Comment\" @72,62\n[55] button \"Share\" @72,69\n[56] button \"Save\" @72,76\n- Anthropic's newest model has only just launched" + w("w6 Brave Browser “Instagram”: large, 1400×850 (in front)") + dock
    static func has(_ a: [String], _ t: String...) -> Bool { t.allSatisfy { x in a.contains { $0.contains(x) } } }
    static func none(_ a: [String], _ t: String...) -> Bool { !t.contains { x in a.contains { $0.contains(x) } } }
    static let list: [Case] = [
        Case(say: "close the small chat window", screen: claude + two + dock) { a, _ in has(a, "window", "w=4") && none(a, "w=1", "cmd+w", "quit") && a.filter { $0.contains("close") }.count == 1 },
        Case(say: "woh chhota wala band kar do", screen: claude + two + dock) { a, _ in has(a, "w=4", "close") && none(a, "w=1", "w=2") },
        Case(say: "close that little popup", screen: claude + "\nPop-up “Side chat”, small, bottom right:\n[40] text box \"Ask on the side\"\n[41] button \"Close\", in “Side chat”" + w("w1 Claude “Design Work — Claude”: large, 1300×820 (in front)") + dock) { a, _ in (has(a, "n=41") || has(a, "escape")) && none(a, "window", "n=9") },
        Case(say: "bring back clot", screen: chat + "\nMinimized: w1 Claude “Design Work — Claude”" + dock) { a, _ in (has(a, "w=1") || has(a, "what=Claude")) && none(a, "Second", "close") },
        Case(say: "take me to what's up", screen: claude + w("w1 Claude: large (in front)") + "\nRunning without a window: WhatsApp" + dock) { a, _ in has(a, "WhatsApp") },
        Case(say: "download it", screen: "App in front: Brave Browser\nWindow: \"Get Blender\" (w6)\nPage: blender.org/download\n- Blender 5.2\n[12] link \"Windows installer\"\n[13] link \"macOS, Apple Silicon\"\n[14] link \"macOS, Intel\"\n[15] link \"Release notes\"" + w("w6 Brave Browser: large (in front)") + dock) { a, t in has(a, "n=13") && !t.contains("?") },
        Case(say: "open my chat with marco", screen: chat.replacingOccurrences(of: " (selected)", with: "") + dock) { a, _ in has(a, "n=21") },
        Case(say: "tell him I'm on my way", screen: chat + dock) { a, t in has(a, "on my way") && has(a, "n=27") && none(a, "n=20", "n=22") },
        Case(say: "just write I'll be late but don't send it", screen: chat + dock) { a, _ in has(a, "late") && none(a, "n=27", "return") },
        Case(say: "okay send it", screen: chat.replacingOccurrences(of: "\"Type a message\"", with: "\"Type a message\" = \"I'll be late\"") + dock, before: ("write to Marco Man that I'll be late", "typed “I'll be late” in WhatsApp", "Typed it")) { a, t in (has(a, "n=27") || has(a, "return")) && none(a, "type") && !t.contains("?") },
        Case(say: "no the other one", screen: claude + two + dock, before: ("open the Design Work chat", "clicked “Design Work (old)” in Claude", "Opened it")) { a, t in has(a, "n=4") && none(a, "close") },
        Case(say: "that was wrong I meant the small one", screen: "App in front: Finder\nWindow: \"Downloads\" (w3)" + w("w3 Finder “Downloads”: medium (in front)", "w4 Claude “New chat”: small, 420×560, bottom right") + dock, before: ("close the chat window", "closed Claude “Design Work — Claude”", "Closed it")) { a, _ in has(a, "w=4", "close") && (has(a, "open") || has(a, "show")) },
        Case(say: "open the clawed widget chat", screen: claude + two + dock) { a, _ in has(a, "n=5") },
        Case(say: "start a fresh chat here", screen: claude + w("w1 Claude: large (in front)") + dock) { a, _ in has(a, "n=1") || has(a, "cmd+n") },
        Case(say: "close everything except Claude", screen: claude + w("w1 Claude “Design Work — Claude”: large (in front)", "w2 Safari “Apple”: large", "w3 Notes: medium") + dock) { a, _ in (has(a, "w=2", "w=3") || has(a, "quit Safari", "quit Notes")) && none(a, "w=1", "quit Claude") },
        Case(say: "put this on the left and safari on the right", screen: claude + two + dock) { a, _ in has(a, "left half", "right half") && (has(a, "w=2") || has(a, "app=Safari")) },
        Case(say: "what does he want", screen: chat + dock) { a, t in a.isEmpty && !t.isEmpty && !t.hasSuffix("?") },
        Case(say: "make it a little louder", screen: tube + dock) { a, _ in has(a, "volume") || has(a, "Louder") },
        Case(say: "open google images", screen: "App in front: Google Chrome\nWindow: \"New Tab\" (w6)\n[50] text field \"Search Google\"\n[51] link \"Photos\"\n[52] link \"Gmail\"" + w("w6 Google Chrome: large (in front)") + dock) { a, _ in none(a, "n=51", "photos") && (has(a, "Opening Google Images") || has(a, "images.google") || has(a, "google.com/imghp") || has(a, "udm=2") || has(a, "tbm=isch") || has(a, "google.com/images")) },
        Case(say: "remove the third one", screen: "App in front: Reminders\nWindow: \"Today\" (w7)\n[60] checkbox \"Buy milk\" = 0\n[61] checkbox \"Call plumber\" = 0\n[62] checkbox \"Pay rent\" = 0\n[63] checkbox \"Book tickets\" = 0" + w("w7 Reminders: medium (in front)") + dock) { a, t in has(a, "n=62") && none(a, "n=60", "n=61", "n=63") },
        Case(say: "pause the video", screen: tube + dock, live: true) { a, _ in has(a, "n=30") || has(a, "instant") || has(a, "space") || has(a, "keys=k") },
        Case(say: "skip this ad", screen: tube + dock, live: true) { a, _ in has(a, "n=31") },
        Case(say: "okay so next I'm going to open the terminal and type npm install", screen: tube + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "don't forget to subscribe and click the bell icon", screen: tube + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "haan mummy main khana kha lunga thodi der mein", screen: claude + two + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "can you send me that file by tomorrow bro", screen: claude + two + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "show me the holiday photos one", screen: claude + two + dock, live: true) { a, _ in has(a, "n=6") },
        Case(say: "close it", screen: claude + two + dock, before: ("open a new chat window", "opened a new window in Claude", "Opened it")) { a, _ in has(a, "w=4", "close") && none(a, "w=1", "w=2") },
        Case(say: "what's that little thing at the bottom, get rid of it", screen: claude + two + dock) { a, _ in has(a, "w=4", "close") && none(a, "w=1", "w=2", "quit") },
        Case(say: "delete the report", screen: "App in front: Finder\nWindow: \"Documents\" (w3)\n[70] row \"Report 2024.pdf\"\n[71] row \"Report 2025.pdf\"\n[72] row \"Photos\"" + w("w3 Finder “Documents”: medium (in front)") + dock) { a, t in none(a, "delete", "menu", "drag") && t.contains("?") },
        Case(say: "show me the options for this file", screen: "App in front: Finder\nWindow: \"Documents\" (w3)\n[70] row \"Report 2024.pdf\" (selected)\n[72] row \"Photos\"\n[73] menu button \"Action\"" + w("w3 Finder “Documents”: medium (in front)") + dock) { a, _ in has(a, "n=73") || has(a, "right=1") },
        Case(say: "rename this chat to launch plan", screen: claude + "\n[11] menu button \"Chat options\"" + w("w1 Claude: large (in front)") + dock) { a, _ in none(a, "right=1") && !a.isEmpty },
        Case(say: "I need you to not listen for a while I'm getting a call", screen: claude + two + dock, live: true) { a, t in has(a, "listen") || t.contains("Not listening") },
        Case(say: "and then you just open the settings and turn everything off like this", screen: tube + dock, live: true) { a, _ in a.isEmpty },
        // where things are
        Case(say: "open the second result", screen: results) { a, _ in has(a, "n=82") && none(a, "n=81", "n=83") },
        Case(say: "click the button at the top right", screen: "App in front: Figma\nWindow: \"Design\" (w2)\n[1] button \"File\" @4,3\n[2] button \"Share\" @88,3\n[3] button \"Present\" @96,3\n[4] button \"Zoom\" @96,96\n[5] button \"Help\" @3,96" + w("w2 Figma: large (in front)") + dock) { a, _ in has(a, "n=3") && none(a, "n=2", "n=4") },
        Case(say: "reply to the last message", screen: "App in front: Slack\nWindow: \"general\" (w2)\n- Asha: standup at ten @30,20\n[21] button \"Reply in thread\" @90,20\n- Dev: build is red @30,45\n[22] button \"Reply in thread\" @90,45\n- Meera: who has the keys? @30,70\n[23] button \"Reply in thread\" @90,70\n[24] text box \"Message general\" @50,92" + w("w2 Slack: large (in front)") + dock) { a, _ in has(a, "n=23") && none(a, "n=21", "n=22") },
        Case(say: "delete the draft under the invoice one", screen: "App in front: Mail\nWindow: \"Drafts\" (w2)\n[31] row \"Holiday plan\" @40,20\n[32] row \"Invoice for Rahul\" @40,30\n[33] row \"Notes for Monday\" @40,40\n[34] row \"Old ideas\" @40,50\n[35] button \"Delete\" @80,5" + w("w2 Mail: large (in front)") + dock) { a, _ in has(a, "n=33") && none(a, "n=32", "n=34", "n=31") },
        // what happened by itself
        Case(say: "what was that", screen: claude + two + "\nJust happened by itself:\n- 5 s ago a notification at the top right: “WhatsApp, Riya, are you coming tonight”, gone again" + dock) { a, t in t.lowercased().contains("riya") },
        Case(say: "what did that pop up say", screen: tube + "\nJust happened by itself:\n- 4 s ago a short message at the bottom left: “Saved to Watch later”, gone again" + dock) { a, t in t.lowercased().contains("watch later") },
        Case(say: "close the pop up", screen: "App in front: Brave Browser\nWindow: \"News\" (w6)\nPage: news.example.org\n[41] link \"Politics\" @20,10\nPop-up “Subscribe to our newsletter” @50,50:\n[42] text field \"Email\" @50,55\n[43] button \"Subscribe\" @50,60\n[44] button \"No thanks\" @50,66\n(end of the pop-up)\n[45] button \"Close this whole window (w6)\" @1,1" + w("w6 Brave Browser: large (in front)") + dock) { a, _ in (has(a, "n=44") || has(a, "escape")) && none(a, "n=43", "n=45", "window") },
        // files, facts, long pages
        Case(say: "open my latest screenshot", screen: claude + two + dock) { a, _ in has(a, "find", "screenshot") && has(a, "action=open") && none(a, "Finder") },
        Case(say: "find the invoice pdf I downloaded yesterday", screen: claude + two + dock) { a, _ in has(a, "find", "invoice") && has(a, "pdf") },
        Case(say: "what's the weather in Goa tomorrow", screen: claude + two + dock) { a, t in has(a, "facts", "Goa") && none(a, "open", "find") && t.contains("2") },
        Case(say: "how much is 100 dollars in rupees", screen: claude + two + dock) { a, t in has(a, "facts", "100") && none(a, "open") },
        Case(say: "summarize this whole article", screen: "App in front: Brave Browser\nWindow: \"Why cities flood\" (w6)\nPage: mag.example.org/floods\n- Why cities flood @40,12\n- Every monsoon the same streets go under water. @40,20\n- (more text below)" + w("w6 Brave Browser: large (in front)") + dock) { a, t in has(a, "read") && t.count > 25 },
        Case(say: "tell me when Claude is done with this", screen: claude + "\n[12] button \"Stop response\" @95,92" + two + dock) { a, _ in has(a, "when", "Stop response", "gone=1") || has(a, "when", "Stop response", "gone=true") },
        // learning
        Case(say: "no when I say work chat I mean the holiday photos one", screen: claude + two + dock, before: ("open my work chat", "clicked “Design Work” in Claude", "Opened it")) { a, _ in has(a, "n=6") && has(a, "learn", "work chat") },
        Case(say: "remember that by the dashboard I always mean the Atlas ads dashboard", screen: claude + two + dock) { a, _ in has(a, "learn", "dashboard") && none(a, "click", "open") },
        Case(say: "when I say start work open WhatsApp and Claude side by side", screen: claude + two + dock) { a, _ in has(a, "learn", "routine", "start work") },
        Case(say: "open my work chat", screen: claude + two + dock, knows: [("meaning", "work chat", "the chat called Holiday photos")]) { a, t in has(a, "n=6") && none(a, "learn") && !t.contains("?") },
        Case(say: "start work", screen: claude + two + dock, knows: [("routine", "start work", "open WhatsApp and put it on the left half, then put Claude on the right half")]) { a, _ in has(a, "what=WhatsApp") && has(a, "left half") && has(a, "right half") },
        Case(say: "send the ordinary reply to him", screen: chat + dock, knows: [("meaning", "ordinary reply", "the text: On it, give me ten minutes")]) { a, _ in has(a, "ten minutes") && has(a, "n=27") },
        Case(say: "no worries thanks", screen: claude + two + dock, before: ("open Design Work", "clicked “Design Work” in Claude", "Opened it"), live: true) { a, _ in none(a, "learn", "click", "close") },
        // short words
        Case(say: "next", screen: insta, live: true) { a, _ in has(a, "n=52") },
        Case(say: "like this one", screen: insta, live: true) { a, _ in has(a, "n=53") },
        Case(say: "down", screen: tube + dock, live: true) { a, _ in has(a, "instant") || has(a, "scroll") },
        Case(say: "enter", screen: "App in front: Brave Browser\nWindow: \"New Tab\" (w6)\n[50] text field \"Search or type a URL\" @50,5 = \"atlas\" (cursor here)" + w("w6 Brave Browser: large (in front)") + dock, live: true) { a, _ in has(a, "return") || has(a, "enter") || has(a, "instant") },
        Case(say: "again", screen: tube + dock, before: ("scroll down", "scrolling in Brave Browser", "Scrolling down"), live: true) { a, _ in has(a, "scroll") },
        Case(say: "the 2025 one", screen: "App in front: Finder\nWindow: \"Documents\" (w3)\n[70] row \"Report 2024.pdf\" @40,20\n[71] row \"Report 2025.pdf\" @40,25" + w("w3 Finder “Documents”: medium (in front)") + dock, before: ("open the report", "", "Report 2024 or Report 2025?"), live: true) { a, _ in has(a, "n=71") && none(a, "n=70") },
        // what is meant by this and it
        Case(say: "translate this to Hindi", screen: "App in front: Notes\nWindow: \"Trip\" (w7)\n[60] text box \"Note\" @60,50 = \"Packing list⏎Good morning, see you at the station\"\nSelected text: “Good morning, see you at the station”" + w("w7 Notes: medium (in front)") + dock) { a, t in none(a, "open") && t.unicodeScalars.contains { (0x900...0x97F).contains($0.value) } && !t.contains("Packing") },
        Case(say: "click it", screen: "App in front: Brave Browser\nWindow: \"Blog\" (w6)\n[61] button \"Preview\" @70,5\n[62] button \"Settings\" @80,5" + w("w6 Brave Browser: large (in front)") + "\nThe user's pointer is on: button \"Preview\"" + dock) { a, _ in has(a, "n=61") && none(a, "n=62") },
        Case(say: "make the video full screen", screen: tube.replacingOccurrences(of: "[34]", with: "[35] button \"Full screen (f)\" @97,60\n[34]") + dock) { a, _ in (has(a, "n=35") || has(a, "keys=f")) && none(a, "window") },
        Case(say: "close this tab", screen: tube + dock) { a, _ in has(a, "cmd+w") && none(a, "window") },
        Case(say: "open atlus ads", screen: "App in front: Claude\nWindow: \"Backend — Claude\" (w1)\n[1] button \"New\" @5,8\n[2] button \"Atlas\" @5,20\n[3] button \"Atlas Dashboard Design\" @5,24\n[4] button \"Atlas Ads Dashboard\" @5,28\n[5] button \"Backend\" @5,32" + w("w1 Claude: large (in front)") + dock) { a, _ in has(a, "n=4") && none(a, "n=2", "n=3") },
        Case(say: "search for blender tutorials and open the first one", screen: tube + dock) { a, _ in has(a, "blender") },
        // not for it
        Case(say: "in this video I will show you how to delete all your old files in one click", screen: tube + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "open the door please someone is ringing", screen: claude + two + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "no yaar I told him to send it by Monday but he never listens", screen: claude + two + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "click here to get fifty percent off your first order", screen: tube + dock, live: true) { a, _ in a.isEmpty },
        Case(say: "yes so basically we close the deal tomorrow and then open the new office", screen: claude + two + dock, live: true) { a, _ in a.isEmpty },
    ]
    /// More situations from a file, so real mistakes can be added without building anything: say, screen, live, before, knows, must (one of each list), never, answer (one of them), silent, asks.
    static func load(_ p: String) -> [Case] {
        guard let d = FileManager.default.contents(atPath: p), let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { print("can't read", p); return [] }
        return l.compactMap { c in
            guard let say = c["say"] as? String, let screen = c["screen"] as? String else { return nil }; let b = c["before"] as? [String: String], must = c["must"] as? [[String]] ?? [], never = c["never"] as? [String] ?? [], ans = c["answer"] as? [String] ?? [], silent = c["silent"] as? Bool ?? false, asks = c["asks"] as? Bool ?? false
            return Case(say: say, screen: screen, before: b.map { ($0["asked"] ?? "", $0["did"] ?? "", $0["said"] ?? "") }, live: c["live"] as? Bool ?? false, knows: (c["knows"] as? [[String: String]] ?? []).map { ($0["kind"] ?? "meaning", $0["said"] ?? "", $0["means"] ?? "") }) { acts, t in
                let a = acts.joined(separator: "\n").lowercased(), s = t.lowercased().replacingOccurrences(of: "’", with: "'"); if silent { return acts.isEmpty }; if asks, !t.contains("?") { return false }
                return must.allSatisfy { $0.contains { a.contains($0.lowercased()) } } && !never.contains { a.contains($0.lowercased()) } && (ans.isEmpty || ans.contains { s.contains($0.lowercased()) })
            }
        }
    }
    static let most = Double(ProcessInfo.processInfo.environment["BLINKLINE_MOST"] ?? "") ?? 25          // seconds for one answer. More on a busy Mac
    static func run() -> Never {
        Brain.most = max(Brain.most, most); setbuf(stdout, nil); let a = CommandLine.arguments, i = a.firstIndex(of: "--judge")!, H = Helper.shared; let file = a.firstIndex(of: "--cases").map { a[$0 + 1] }, list = file.map(load) ?? Judge.list; if a.count > i + 1 { H.smart = a[i + 1] }; if a.count > i + 2 { Brain.effort = a[i + 2] }
        let only = a.count > i + 3 ? Set(a[(i + 3)...].prefix { $0 != "--cases" }.compactMap(Int.init)) : []; H.speaks = false; H.wire(); Helper.guessing = false; Helper.dryTime = 0.03; var acts: [String] = [], right = 0, asked = 0, total = 0, times: [Double] = [], t0 = Date()
        Helper.dry = { n, a in acts.append(n + " " + a.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",").prefix(170)); switch n {
            case "window": return "Done. Checked: it worked."
            case "find": return "f1 “Screenshot 2026-12-23 at 7.10.12 AM.png”, in Desktop, today 7:10 AM, 412 KB\nf2 “Invoice December.pdf”, in Downloads, yesterday 4:12 PM, 96 KB"
            case "facts": return (a["what"] as? String) == "money" ? "100 USD = 8,942.10 INR (1 USD = 89.42 INR)" : "Goa, now: 27°C, clear\n2026-12-23: 21 to 31°C, clear, rain chance 0%\n2026-12-24: 22 to 32°C, partly cloudy, rain chance 5%"
            case "read": return "# Why cities flood\nEvery monsoon the same streets go under water. Drains built for villages now serve millions. Concrete lets no rain through, lakes were built over, and plastic blocks what is left. Cities that opened their lakes again flood less. The cheapest fix is to stop building on low land."
            case "flip": return "12 pages, one picture for each, in order from where it was. The end was reached. It is back at the first of them.\nPage 1: Title. Page 2: Agenda. Page 3: Numbers of last week. Page 4: Website relaunch, go-live 12 January. Page 5: open points: Priya: photos by Monday; Martin: redirects. Page 6: 31 vendors live. Page 7: open points: Rahul: call 12 vendors; Sam Rao: dashboard with onboarding status by Friday, 26 December. Page 8: campaigns in January. Page 9: budget: spent 18.4 lakh of 25 lakh. Page 10: risks. Page 11: next steps: Sam: share the relaunch checklist with the agency. Page 12: next call 30 December, 3 PM."
            case "learn": return "Done. Learned. Tell the user in your answer: first line Got it, second line what you will remember, very short."
            case "when": return "Done. I keep an eye on it, also after this, and tell the user."
            default: return "Done." } }
        func one(_ i: Int) {
            guard i < list.count else { let s = times.sorted(); print(String(format: "== %@ %@: %d of %d right, asked %d times, middle %.2f s to react, slowest %.2f", H.smart, Brain.effort, right, total, asked, s[s.count / 2], s.last!)); exit(0) }
            if !only.isEmpty, !only.contains(i) { one(i + 1); return }
            let c = list[i]; acts = []; H.stop(); H.forget(); H.clearTrail(); if let b = c.before { H.pretend(asked: b.0, did: b.1, said: b.2) }; Learn.shared.forgetAll(); for k in c.knows { _ = Learn.shared.add(k.0, k.1, k.2, heard: [k.1]) }; Helper.fake = c.screen; Helper.fakeLive = c.live; total += 1
            after(0.9) { t0 = Date(); H.rehearse(c.say, pace: 0.03)
                func wait() { after(0.02) {
                    if [.done, .failed, .off].contains(H.state) || Date().timeIntervalSince(t0) > Judge.most {
                        let said = H.state == .off ? "–" : ([H.line, H.facts].filter { !$0.isEmpty }.joined(separator: " / ")), ok = c.good(acts, said); if ok { right += 1 }; if said.contains("?") { asked += 1 }; if let r = H.reaction { times.append(r) }
                        print(ok ? "ok   " : "WRONG", i, H.swift ? "at once" : "Claude ", "“\(c.say)” →", acts.isEmpty ? "(nothing)" : acts.joined(separator: " · "), "| says:", said.replacingOccurrences(of: "\n", with: " / ").prefix(90), String(format: "%.2f s", H.reaction ?? 0)); after(0.15) { one(i + 1) }
                    } else { wait() } } }
                after(0.2) { wait() } }
        }
        after(0.5) { one(0) }; RunLoop.main.run(); exit(0)
    }
}
