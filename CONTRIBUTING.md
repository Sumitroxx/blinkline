# Contributing

Thanks for looking. Small, focused changes are the easiest to review.

## Build and test

You need macOS 15 or later and Apple's free Command Line Tools. Xcode isn't needed.

```sh
ARCHS=$(uname -m) DMG=no zsh make-app.sh                       # dist/Blinkline.app for this Mac
dist/Blinkline.app/Contents/MacOS/Blinkline --self-test        # must end with "All checks passed"
```

The self-test clicks nothing and sends nothing. [How Blinky works](docs/how-it-works.md) describes two longer tests, `--judge` and `--flow`.

## Where things are

| Part | Files in `Sources/` |
|---|---|
| Blinky: listening, deciding, acting | `Helper`, `Sound`, `Reflex`, `Aim`, `Hands`, `Watch`, `Learn` |
| Blinky's safety check | `Guard`, in `Hands.swift` |
| The panel: window, pages, cards | `Notch`, `PagesA`, `PagesB`, `Cards`, `Live` |
| Chats and the ask box | `Chats` |
| Tests | `SelfTest`, `Judge`, `Flow`, and `tests/` |

## Rules that don't bend

- **Safety first.** A change to `Guard` needs a test in `SelfTest.swift`. Blinky must ask before it sends, pays, deletes or grants a permission, and must never type a password.
- **No sign-ins.** Nothing may read, copy or store a Claude sign-in or anything from the keychain.
- **No tracking, and no new servers** without an issue that discusses it first.
- **No private data** in code, tests, screenshots or logs. Use invented names.

## Sending a change

Open an issue first if the change is large. In the pull request, say what changed, why, and how you tested it.
