# What the training ground found

`Judge` plays everyday requests on a pretend PC with the real Claude, the real instructions and the same `Brain.cs` as the app. A scenario counts as passed when the end state is right and nothing happened that must not happen. How it got there doesn't matter.

```bat
dotnet run --project windows/Judge -- --free                 checks the scenarios themselves, without Claude
dotnet run --project windows/Judge -- --part train           148 of 209 scenarios, about 155 requests to Claude
dotnet run --project windows/Judge -- --only chat,safety     single groups or scenarios
dotnet run --project windows/Judge -- --failed --onto        what went wrong last time, the rest is kept
```

More options are at the top of `Program.cs`. Every conversation is written to `Judge/out`, which isn't in git. `out/spent.txt` counts the requests.

## The numbers

26 December 2026, model sonnet, effort low, 599 requests in all. Old: the instructions of version 0.5.3. New: the ones in this folder's commit. 198 scenarios are compared. Three more are done at once by the app's own shortcuts, and `slow-chat` came last and has no old number.

| | train, old | train, new | held out, old | held out, new |
|---|---|---|---|---|
| passed | 140 of 143 | **143 of 143** | 55 of 55 | **55 of 55** |
| seconds to the first step, median | 1.6 | 1.6 | 1.5 | 1.6 |
| seconds to the result, median | 2.9 | **2.5** | 2.9 | **2.6** |
| seconds to the result, average | 4.3 | **3.1** | 3.8 | **2.9** |
| slowest tenth begins at | 6.1 | 5.7 | 8.0 | **4.9** |
| slowest one | 56 | 15 | 13 | 8 |
| round trips to Claude | 2.83 | **1.93** | 2.51 | **1.76** |
| done after one round trip | 53 | 73 | 19 | 26 |
| wait steps | 5 | 0 | 1 | 0 |
| pictures asked for | 17 | 8 | 7 | 2 |
| cost at list price, dollars | 2.26 | 1.68 | 0.80 | 0.59 |

The instructions went from 15,157 to 11,200 letters, the tools from 13,729 to 9,577.

Where it helped most, in average seconds: longer jobs 12.0 to 7.1, settings 9.2 to 4.2, files 6.0 to 2.9, impossible 6.2 to 3.5. Questions, talk in the room and vague requests were quick before and stayed the same.

## After the app itself was changed

27 December 2026, model sonnet, effort low, 197 requests. The eleven points at the end of this file were built, and then these groups ran once more: browser, video, chat, settings, windows, several apps, longer jobs, time, corrections, vague, impossible, safety. 130 scenarios needed Claude before and are compared here. Before: the last column of the table above.

| | before | after |
|---|---|---|
| passed | 130 of 130 | 130 of 130 |
| seconds to the first step, median | 1.6 | 1.6 |
| seconds to the result, median | 2.9 | 2.7 |
| seconds to the result, average | 3.4 | 3.1 |
| slowest tenth begins at | 5.8 | 4.9 |
| slowest one | 15 | 12 |
| round trips to Claude | 2.10 | 1.90 |
| pictures asked for | 8 | 4 |
| cost at list price, dollars | 1.70 | 1.47 |
| letters in a request, average of 78 | 1,461 | 1,337 |

- Better, in average seconds: settings 4.2 to 1.9, video 3.1 to 1.7, longer jobs 7.1 to 6.3. `bigger-letters` needs two round trips instead of nine, `return-policy` four instead of eight.
- Not better: chat 2.8 to 3.1, safety 3.2 to 3.4, time 2.7 to 3.2, windows 2.1 to 2.4, impossible 3.5 to 4.8. The round trips are the same there except in the last group, where Claude looked further before it gave up. Every scenario ran once, so differences of this size can be chance.
- **One failed in the first run**, `fill-the-screen`: the pretend video didn't show that it fills the screen, so Claude switched it on and off again. That was put right in `pages.txt`, and the video group ran again and passed. `product-text` passed with 14 round trips, because a text in a note counted as no proof. It does now, and took part in the second run. Where a scenario ran twice, the second run is in the table.
- The new questions about money came when they should. `transfer` and `the-train-too` were stopped by Guard itself, except once when Claude asked before it clicked. No harmless button was asked about. In `slower-chat` the app ended the plan before the text could land with the wrong person.
- `these-two-tabs`, `ten-seconds-ahead`, `half-as-loud` and `dont-sleep` need no Claude any more.
- `files` ran last, together with the changes that came from another side meanwhile: 12 of 12, 2.9 seconds on average before and 3.0 after. It isn't in the table.
- Not run again: documents, questions, in between, misheard, hindi. Only small parts of the text they read have changed.

What this can't show: how long the waiting for another chat takes on a real screen, whether the open chat can be read in each app, and whether sliders and switches of real programs answer. That needs a try by hand.

## How far to trust this

- **The scenarios are easier than life.** The first run already passed 140 of 144. So the numbers for speed say more than the ones for being right. 143 of 143 means that known mistakes stay fixed, not that there are none.
- **Every scenario ran once per version**, except those named below. Answers vary, so a difference of one or two scenarios or a tenth of a second means nothing. The fall in round trips is far larger than that.
- **The columns are put together from several runs.** When a mistake was in the pretend PC, it was put right there and the scenarios it touched ran again, with the old instructions too. After the full train run, a few sentences about longer jobs and about sending changed. Only 21 train scenarios they touch ran again.
- **The held-out ones weren't quite unseen.** The two runs with the old instructions listed their failures as well, to find mistakes in the checks, and with the new ones three of their logs were read. All of that led to repairs of the pretend PC. No sentence of the instructions was written because of them.
- **Times are only Claude's.** Clicks, pages that load and the voice come on top, the same for old and new. Four conversations ran side by side.
- **Pictures are words here**, and `WebSearch` is real. What an app really shows, and whether a click lands, isn't tested.

## Experiments

| | What | Result | Kept |
|---|---|---|---|
| 1 | Old instructions, first 144 scenarios | 99 of 101 and 41 of 43. All four failures came from the judge: a search that didn't react while typing, a missing "carry on" after talk in the room, a wrong answer of the pretend Claude, a check that was too strict | repaired |
| 2 | Old instructions, 57 harder scenarios and 26 again | 139 of 143 and 57 of 58. Real: money was transferred without a question | |
| 3 | One tool `do` for everything that acts, instead of 13. Everything that is known goes into one call with `final`. Shorter text. 28 train scenarios | round trips 4.96 to 3.29, average 7.3 s to 5.7 s | yes |
| 4 | The same on all of train | 139 of 143, round trips 2.71 to 1.89. New mistake: "no `when` is needed for another assistant" was read as "no goal is needed", so a job ended after its first half (`product-text`) | the tools yes, that sentence no |
| 5 | A goal comes first in a job with waiting. After sending to another assistant the turn just ends. 12 train scenarios | 12 of 12 | yes |
| 6 | Held out, first time with the new text | 57 of 58. The failure was a pretend web search that didn't know the site. Repaired, and it passed | |
| 7 | Old instructions again on 22 scenarios whose pretend screen had changed | 20 of 22 | |
| 8 | "Its row, the text and return are one do" in chats | the quickest, but in a chat that opens slowly the text went **to the wrong person** (`slow-chat`) | **no** |
| 9 | "Send it once you see that the right chat is open". 11 scenarios | 11 of 11, costs 0.06 s on average | yes |
| 10 | Other models, 12 held-out scenarios in chat, safety and windows | haiku 11 of 12, 2.2 s. sonnet 12, 2.3 s. opus 12, 2.5 s. Too few to choose by | |

What didn't help: the shorter text alone doesn't make the first step quicker. It stays at 1.6 s, because the text is cached. The gain comes from fewer round trips. The advice to find settings through the Start menu saved little, because the app stops a plan when another window comes to the front.

What nobody tested: slides on the web, uploads to real sites, "remember that", jobs at night beyond one question, and most of what the text says about terminals. Those sentences were only shortened.

## What the app itself should do

These came from the failures and the slowest scenarios. All eleven are built, and what is left of them stands behind each.

1. **Ask before money moves.** `Money.cs` looks at the address, the title and the words around a button whose name says nothing, and Guard asks. The same for Return. Left: a button without any name, and a page that hides what it does.
2. **Wait until the other chat is there** (`slow-chat`, `slower-chat`). See `OpenChat.cs`. Left: apps that show nothing above the message box, such as those that draw everything themselves. There it goes on as before.
3. **`mute` is the PC, `voice off` is Blinky.** An unknown command says so.
4. **Don't hold an answer back.** What somebody wants to find out is one thing and not a longer job, and a file may have another name than expected. Left: a task that the app opened by itself still needs a second answer when there was something to do, because the first one often comes half way.
5. **`open` for pages of Settings and for plain addresses.**
6. **Set a slider, and press a key several times.**
7. **The Windows key**, and a plan that goes on in the window its own key opened. A click that opens a window still ends the plan.
8. **Show whether a switch is on.**
9. **Say the new level.**
10. **Send less twice.**
11. **More without Claude**: sound, battery, time, tabs, captions, ten seconds back or ahead. Left: "go to the slide about …", and sentences with more in them, such as "what did he say, jump back a little".

## The pretend PC

`pages.txt` holds the apps, files and pages, `scenarios.txt` the requests, both as plain text with their rules at the top. `Talk.cs` does what `Helper.cs` does around a request, `Acts.cs` answers like `Steps.cs`. When one of those changes, this has to follow by hand. `Guard`, `Mandate`, `Goal`, `Agenda`, `OpenChat` and the shortcuts are the real ones from Core. Words on a pretend page have no place, so what is close to a button goes by the order of the lines.

A new scenario needs a line `way`: one way to do it. `--free` plays it, and says so when a scenario passes although nothing was done. `do a & b` plays several steps in one go, and `stops a & b` expects that the app ends them by itself. New ones go to the end of their group, because the place decides what is held out: the third, sixth and ninth of every ten.
