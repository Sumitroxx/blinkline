<img src="docs/icon.png" width="96" align="right" alt="Blinkline icon: two white eyes on black">

# Blinkline

**Talk to your Mac, and it does it. Blinkline is a small line of light at the top of your screen, and Blinky, the voice helper, lives in it.**

Free and open source, for Macs with or without a camera notch.

[![Blinky does five tasks in a row: it fixes the spelling in a list, adds three items, makes the title bold, checks the weather and sets a timer](docs/blinky.gif)](docs/blinky.mp4)

*A real screen recording: five tasks, one take, normal speed. The tasks were typed; you can also say them. [Watch it as a video](docs/blinky.mp4), without sound.*

## Two features in one app

| | What it does | What it needs |
|---|---|---|
| **1. Blinky, the voice helper** | You say what you want, and it clicks, types and opens things on your Mac while you watch. | [Claude Code](https://code.claude.com/docs/en/overview), signed in on this Mac |
| **2. The panel** | Music, a focus timer, switches, a file shelf, notes and more, one move of the pointer away. | nothing |

They share one app because Blinky shows itself in the panel: that it is listening, what it heard, the step it is on, and a Stop button. Without Claude Code, Blinky's page stays hidden and the panel works on its own.

## Install

You need **macOS 15 or later**, on an Apple or Intel Mac. The glass look needs macOS 26.

**With Terminal.** This builds the app on your own Mac, so macOS opens it without a warning. If Apple's free Command Line Tools are missing, it asks macOS to install them first.

```sh
git clone https://github.com/Sumitroxx/blinkline.git && zsh blinkline/install.command
```

**With the ready-made app.** **[Download Blinkline.dmg](https://github.com/Sumitroxx/blinkline/releases/latest/download/Blinkline.dmg)** and drag **Blinkline** to Applications. The app isn't signed with a paid Apple developer account, so macOS stops it the first time:

1. Open Blinkline, then close the message that appears.
2. Go to **System Settings, Privacy & Security**, scroll down and press **Open Anyway**.

A short guide then asks what you use and sets it up.

<details>
<summary>See the guide</summary>

![Four steps of the first-time guide, with sample data](docs/setup.png)

</details>

## 1. Blinky, the voice helper

Switch Blinky on from its page, tap the right `Option` key, and talk. For example:

- "Open the budget and make the title bold"
- "Search YouTube for lo-fi music"
- "Reply that I'll be ten minutes late"
- "Next slide"

Blinky reads the window in front, decides the steps with your own Claude, and carries them out with your real pointer and keyboard. Simple commands such as "next slide" run at once, without asking Claude.

![Flowchart: you speak, words become text, a simple command runs at once and anything else goes to your own Claude, every step passes a safety check, risky steps ask you first, then Blinky looks again until the task is done](docs/fig/how-blinky-works.svg)

**It can finish longer tasks.** Ask Blinky to get another chat to do a job, and it waits for the reply, answers and goes on until the job is done. It gives up after three failed tries, 30 rounds or six hours, and it still asks before anything risky.

**You stay in charge.** Blinky asks before it sends, pays, deletes or changes a permission. It never types passwords. Move the mouse and it waits. `Esc` stops it.

**It isn't perfect.** In one morning's log of an earlier version, 51 of 69 requests were done. It recognizes buttons by their labels, so it can miss one. The five tasks in the recording above were filmed three times, and all 15 got done. In two of those takes it first made the whole list bold, noticed, undid it and then did it right. Watch it while it works, and don't leave it alone with anything important.

## 2. The panel

[![Blinky works on a request, then the panel opens and shows its pages](docs/demo.gif)](docs/demo.mp4)

*Illustration: the app's own interface, drawn with sample data. Not a live recording. [Watch the 40-second film](docs/demo.mp4), without sound.*

- **Closed, it's one line.** Grey means quiet, gliding means Claude is working, amber means a chat needs you, green means a chat is done.
- **Music:** artwork, a scrubber, and a button that jumps to the tab or app that's playing.
- **Focus:** a dial you turn like a kitchen timer. During breaks the screen can go dark, except while your microphone is in use.
- **Controls:** keep awake, dark mode, Wi-Fi, mic, lock, screenshot, color picker, mirror, read aloud and more.
- **Shelf:** drag files, images or text to the line and take them out again anywhere, or drop them on the AirDrop side.
- **Notes:** a notepad that turns into a teleprompter right under the camera.
- **Mac:** processor, memory, network, battery, and the apps using the most memory.
- **Claude:** every Claude Code chat on this Mac, and a box that asks Claude or does small things directly, such as `timer 10`, `volume 40` or `23*7`. This page also needs Claude Code.
- **Plan usage:** how much of your 5-hour and weekly Claude limits is left, and whether you'll run out early. The numbers come from Claude's own `/usage` command, which costs nothing.

You choose which pages you see.

![Four pages: Home, Claude, Focus and Controls](docs/pages.png)

*Drawn with sample data.*

## Keys

| Key | What it does |
|---|---|
| right `Option`, or `Control Option L` | talks to Blinky |
| `Control Option N` | opens and closes the panel |
| `Control Option K` | opens the ask box |
| arrow keys, `Command 1` to `9`, or a two-finger swipe | changes the page |
| `Esc` | stops Blinky, or closes the panel |

## Privacy

![Diagram: Blinky, the claude tool and the panel run on your Mac. Your words, name, window text and sometimes a picture go to Claude, speech goes to Apple only if your Mac can't handle your language, and weather or currency questions go to public services](docs/fig/what-leaves-your-mac.svg)

- **No account, no tracking, no server of ours.** The app opens no network ports.
- **Your Claude sign-in stays with Claude.** Blinkline starts the `claude` tool that is already on your Mac. It never asks for your password, and it has no code that reads or stores your sign-in. The plan usage numbers come from that same tool.
- **What Blinky sends to Claude:** what you said, your name as set on this Mac, the text of the window in front, and, when text isn't enough, a picture of your screen. Password managers are cut out of the picture. Pictures are kept in memory for a minute at most.
- **When Blinky looks:** only when you talk to it, or while it works on a task you gave it. For a longer task it checks one window for the words it waits for, also when it isn't listening.
- **What the ask box sends to Claude:** your question, or a file from the shelf when you ask about it. It can't run or change anything.
- **Your voice** is turned into text on your Mac when macOS supports that for your language. If not, Apple's speech service does it.
- **Weather and currency** questions go to open-meteo.com and open.er-api.com, with just the place or the currency.
- **Clipboard history** is off by default, kept in memory only, and skips what password managers mark as secret.

## Use it from your own scripts

```sh
blinkline say "Backup finished" "42 GB copied" --icon externaldrive.fill
blinkline progress film 35 "Exporting"     # a ring that fills up
blinkline done film "Export finished"      # with confetti
blinkline timer 25
```

The command can only show things and start timers. It can't run anything. To use it, link it once:

```sh
sudo ln -s "$HOME/Library/Application Support/Blinkline/blinkline" /usr/local/bin/blinkline
```

## FAQ

**Does Blinky cost anything?**
Blinkline is free. What Blinky uses counts toward your own Claude plan or API bill, under [Anthropic's terms](https://code.claude.com/docs/en/legal-and-compliance). This is an independent project. It isn't made or endorsed by Anthropic.

**Which permissions does it need?**
The panel needs none to start. Blinky needs Accessibility, Microphone and Speech Recognition, and Screen Recording for pictures. Showing other apps' notifications needs Accessibility too. macOS asks you each time, and you can say no.

**Why does macOS warn me about the download?**
Apple charges for the developer account that removes the warning. The Terminal install avoids it, because the app is built on your own Mac.

**Why isn't it in the App Store?**
Now Playing, brightness and the screen lock use parts of macOS that Apple doesn't document. A macOS update can break them, and the App Store doesn't allow them.

**Does it change my Claude Code settings?**
Yes, if "Tell me when a chat needs me" is on. The setup guide suggests it, and you can switch it off there. It adds itself to `~/.claude/settings.json` and keeps a copy of the old file next to it.

**How do I remove it?**
Turn off "Tell me when a chat needs me" if you use it, quit Blinkline from its Settings page, and move it to the Trash. Its files are in `~/Library/Application Support/Blinkline`.

## How it works

Building an agent that shares a microphone, a pointer and a screen with a person went wrong in interesting ways. [How Blinky works](docs/how-it-works.md) covers the mechanisms, the measurements and the failures.

```sh
zsh make-app.sh                                               # makes dist/Blinkline.app and dist/Blinkline.dmg
dist/Blinkline.app/Contents/MacOS/Blinkline --self-test       # checks the logic, clicks nothing
```

It's plain Swift, built without Xcode and without packages. The name and version are in `app.conf`.

## Help and ideas

Found a bug, or have an idea? [Open an issue](https://github.com/Sumitroxx/blinkline/issues/new/choose). [CONTRIBUTING.md](CONTRIBUTING.md) shows how to build it, test it and send a change. If Blinkline is useful to you, a star helps other people find it.

## Licence

[MIT](LICENSE)
