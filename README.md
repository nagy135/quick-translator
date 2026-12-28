# quick-translator

A floating macOS panel for German and English. Type or paste text, press Return, then paste the answer wherever you need it. Quick Translator copies the finished plain text automatically and keeps the panel open for review.

## Install

Requires macOS 14 or newer, Swift 6 with the macOS SDK, and a current Claude Code CLI signed in with your Claude account. The app looks for `claude` in Homebrew's standard locations, `~/.local/bin`, and the system path.

```sh
claude auth status
swift test
./scripts/install.sh
```

The installer builds and signs Quick Translator locally and places it in `/Applications` or `~/Applications`. Run the same script to update. Open **Quick Translator** from Spotlight, Finder, or [Keybind Launcher](https://github.com/nagy135/keybind-launcher). The app has no Dock icon and registers no shortcuts of its own.

To use Option+T, add this entry under Keybind Launcher's existing `[apps]` table. If Home Manager generates the configuration, edit its source instead.

```toml
"alt+t" = "Quick Translator"
```

## Keyboard

| Key | Action |
| --- | --- |
| Tab | Cycle German → English, English → German, German → German 🔧 |
| Shift+Tab | Toggle Prettify |
| Return | Submit and automatically copy the result |
| Shift+Return | Insert a line break |
| Command+Return | Copy the result again |
| Escape | Cancel any pending request, dismiss the panel and return focus to the previous app |

The first launch starts in German → English with Prettify off. Switching modes keeps your draft. Dismissing the panel clears the text and keeps the mode and Prettify setting until the app quits.

With Prettify off, translations stay close to the source. Fix German makes minimal spelling, punctuation and grammar corrections. With Prettify on, Claude also smooths the wording. Fix German underlines changed words for short texts. Underlines stay out of the clipboard.

## How it works

Each submission runs the installed Claude Code CLI with `--model sonnet --effort low` using its existing login. This requires an internet connection and sends the submitted text to Anthropic. Usage counts against your account. The app passes text through standard input, disables tools, and requests no session persistence. It never reads the clipboard automatically.

Editing the input, changing settings or dismissing the panel cancels a pending translation. Failed, canceled and incomplete responses leave the clipboard alone. Review the result before pasting important text.
