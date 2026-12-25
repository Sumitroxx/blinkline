<img src="docs/icon.png" width="96" align="right" alt="Notch icon: two white eyes on black">

# Notch

**A small line of light at the top of your Mac's screen that opens into music, timers, switches, files and your Claude Code chats.**

It works on Macs with or without a camera notch. It's free, open source and has no account.

[![The line opens into a panel, then shows three Claude Code chats](docs/demo.gif)](docs/demo.mp4)

*Illustration: the app's own interface, drawn with sample data. Not a live recording. [Watch the 40-second film](docs/demo.mp4), without sound.*

## Install

You need **macOS 15 or later**, on an Apple or Intel Mac. The glass look needs macOS 26.

**With Terminal.** This builds the app on your own Mac, so macOS opens it without a warning. If Apple's free Command Line Tools are missing, it asks macOS to install them first.

```sh
git clone https://github.com/Sumitroxx/notch.git && zsh notch/install.command
```

**With the ready-made app.** Download `Notch.dmg` from [Releases](https://github.com/Sumitroxx/notch/releases) and drag **Notch** to Applications. The app isn't signed with a paid Apple developer account, so macOS stops it the first time:

1. Open Notch, then close the message that appears.
2. Go to **System Settings, Privacy & Security**, scroll down and press **Open Anyway**.

A short guide then asks what you use and sets it up.

<details>
<summary>See the guide</summary>

![Four steps of the first-time guide, with sample data](docs/setup.png)

</details>

![Four pages: Home, Claude, Focus and Controls](docs/pages.png)

*Drawn with sample data.*

## What it does

- **Closed, it's one line.** Grey means quiet, gliding means Claude is working, amber means a chat needs you, green means a chat is done.
- **Music:** artwork, a scrubber, and a button that jumps to the tab or app that's playing.
- **Focus:** a dial you turn like a kitchen timer. During breaks the screen can go dark, except while your microphone is in use.
- **Controls:** keep awake, dark mode, Wi-Fi, mic, lock, screenshot, color picker, mirror, read aloud and more.
- **Shelf:** drag files, images or text to the notch and take them out again anywhere, or drop them on the AirDrop side.
- **Notes:** a notepad that turns into a teleprompter right under the camera.
- **Mac:** processor, memory, network, battery, and the apps using the most memory.
- **Claude:** every Claude Code chat on this Mac, and a box that asks Claude or does small things directly, such as `timer 10`, `volume 40` or `23*7`.
- **Helper:** say what you want, and it clicks, types and opens things for you. This is the newest part, so watch it while it works. `Esc` stops it.

You choose which pages you see.

### Keys

| Key | What it does |
|---|---|
| `Control Option N` | opens and closes the panel |
| `Control Option K` | opens the ask box |
| right `Option`, or `Control Option L` | talks to the helper |
| arrow keys, `Command 1` to `9`, or a two-finger swipe | changes the page |
| `Esc` | closes the panel, or stops the helper |

## Do I need Claude?

| You have | You get |
|---|---|
| no Claude | music, focus, controls, shelf, notes and Mac. The Claude and Helper pages stay hidden. |
| Claude Code, signed in on this Mac | all of that, plus your chats, the ask box and the voice helper |

Notch starts the `claude` tool that is already on your Mac. What you use counts toward your own Claude plan or API bill, under [Anthropic's terms](https://code.claude.com/docs/en/legal-and-compliance). This is an independent project. It isn't made or endorsed by Anthropic.

## Privacy

- **No account, no tracking, no server of ours.** The app opens no network ports.
- **Your Claude sign-in stays with Claude.** Notch never asks for your password, and it has no code that reads or stores your sign-in.
- **What the ask box sends to Claude:** your question, or a file from the shelf when you ask about it. It can't run or change anything.
- **What the helper sends to Claude:** what you said, the text of the window in front, and, when text isn't enough, a picture of your screen. Password managers are cut out of the picture. Pictures are kept in memory for a minute at most.
- **When it looks:** only when you talk to it, or while it watches a task you gave it.
- **Your voice** is turned into text on your Mac when macOS supports that for your language. If not, Apple's speech service does it.
- **Weather and currency** questions go to open-meteo.com and open.er-api.com, with just the place or the currency.
- **Clipboard history** is off by default, kept in memory only, and skips what password managers mark as secret.

The helper asks before it sends, pays, deletes or changes a permission. It works by recognizing buttons and labels, so it can miss one. Don't leave it alone with anything important.

## Use it from your own scripts

```sh
notch say "Backup finished" "42 GB copied" --icon externaldrive.fill
notch progress film 35 "Exporting"     # a ring that fills up
notch done film "Export finished"      # with confetti
notch timer 25
```

The command can only show things and start timers. It can't run anything. To use it, link it once:

```sh
sudo ln -s "$HOME/Library/Application Support/Notch/notch" /usr/local/bin/notch
```

## FAQ

**Why does macOS warn me about the download?**
Apple charges for the developer account that removes the warning. The Terminal install avoids it, because the app is built on your own Mac.

**Which permissions does it need?**
None to start. The helper needs Accessibility, Microphone and Speech Recognition, and Screen Recording for pictures. Showing other apps' notifications needs Accessibility too. macOS asks you each time, and you can say no.

**Why isn't it in the App Store?**
Now Playing, brightness and the screen lock use parts of macOS that Apple doesn't document. A macOS update can break them, and the App Store doesn't allow them.

**Does it change my Claude Code settings?**
Yes, if "Tell me when a chat needs me" is on. The setup guide suggests it, and you can switch it off there. It adds itself to `~/.claude/settings.json` and keeps a copy of the old file next to it.

**How do I remove it?**
Turn off "Tell me when a chat needs me" if you use it, quit Notch from its Settings page, and move it to the Trash. Its files are in `~/Library/Application Support/Notch`.

## How it works

Building an agent that shares a microphone, a pointer and a screen with a person went wrong in interesting ways. [How it works](docs/how-it-works.md) covers the mechanisms, the measurements and the failures.

```sh
zsh make-app.sh                                     # makes dist/Notch.app and dist/Notch.dmg
dist/Notch.app/Contents/MacOS/Notch --self-test     # checks the logic, clicks nothing
```

It's plain Swift, built without Xcode and without packages. The name and version are in `app.conf`.

## Licence

[MIT](LICENSE)
