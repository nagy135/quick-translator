# quick-translator

Translate German ↔ English or fix German spelling, grammar and punctuation. Both apps support Prettify and automatically copy completed answers as plain text.

- The macOS panel runs Claude Code locally. It works independently of the server.
- The [Android app](android/) connects to the [Go server](server/) on nixpi over Tailscale. It uses nixpi’s existing Claude Code login. The phone never needs Claude credentials.

## Local history

Select the clock beside the draft to open history above it. The newest entries come first. Search matches both the original and the answer. Each entry shows its direction, date, and Prettify setting when enabled. The blue, indented ↳ row is the result. Each copy button copies its own full text, even when the preview is shortened.

**Restore** reopens the original, answer, direction and Prettify setting without submitting anything or writing to the clipboard. An unfinished draft is saved before you replace it. On Android the keyboard hides while browsing and returns when you close history.

Each device saves submissions and unfinished drafts locally, including unsubmitted text when you dismiss the panel. Failed and cancelled requests remain as drafts. History starts with this version, persists across restarts and has no automatic expiry. The Mac uses a local SwiftData store in `~/Library/Application Support/io.github.nagy135.quick-translator/`. Android uses a private Room database excluded from backup and device transfer. No history is synced. Only explicit submissions go to the translation service.

Use the trash icon on an entry to delete it. The trash icon in the header clears **all** history on this device after confirmation, including entries outside the current search.

## Android

Install the signed APK on Android 8 or later and turn on Tailscale. Open **Quick Translator**, keep the prefilled URL `https://nixpi.tail6650cb.ts.net:8446`, paste the access token and tap **Connect**. The gear opens these settings again. The URL and bearer token are saved in private app preferences with backup disabled. Clearing app data removes them.

- Open the app or share plain text into it. The panel floats above the keyboard. Tap outside to dismiss it.
- Tap the language pair to cycle through German → English, English → German and Fix German. Turn on **Prettify** to smooth the wording. The panel remembers these settings.
- Tap **Translate** or **Fix German** to submit. Changed words are underlined in short German corrections. The clipboard gets plain text only.
- Editing the draft, changing the mode, switching Prettify or tapping **Cancel** cancels the request. If the server is unreachable, the draft stays available for retry. The app never queues text for later submission.

### Build and test

Use JDK 17, Android SDK 36 with Build Tools 36.0.0, Go 1.23+ and OpenSSL. Set `ANDROID_HOME` to the SDK directory and add its `platform-tools` directory to your path.

```sh
(cd server && go test -race ./... && go vet ./...)
(cd android && ./release.sh)
```

The release script runs Android tests and lint, builds the release APK and verifies its signature. The result is `android/app/build/outputs/apk/release/QuickTranslator.apk`. Keep the signing key and password in `~/.android/quick-translator/` backed up privately. The script creates them on the first run. Updates must use the same key.

### Local development

To use a development server, sign in to Claude Code locally and run the following in one terminal. Keep the printed token private.

```sh
cd server
claude auth status
export TRANSLATOR_TOKEN="$(openssl rand -hex 32)"
printf '%s\n' "$TRANSLATOR_TOKEN"
go run .
```

With a development emulator connected, run the following from the repository root in another terminal.

```sh
cd android
./gradlew installDebug
adb reverse tcp:8787 tcp:8787
```

Set the server URL to `http://127.0.0.1:8787` and enter the development token. Only debug builds permit HTTP on loopback. Debug and release builds have different signing keys, so use a separate emulator for testing.

### Server contract

The server listens on `127.0.0.1:8787` unless overridden with `TRANSLATOR_ADDR`. Both endpoints require an `Authorization: Bearer <TRANSLATOR_TOKEN>` header.

| Endpoint | Behavior |
| --- | --- |
| `GET /healthz` | Returns 204 for a valid token without invoking Claude. |
| `GET /v1/ws` | Upgrades to a WebSocket. Use one connection per submission. |

Each message is a JSON object. The client assigns a fresh ID. The server echoes it in the answer and closes the socket. A matching cancellation or disconnect stops the CLI process.

| Event | Example |
| --- | --- |
| Submit | `{"type":"translate","id":"123","text":"Hallo!","mode":"de-en","prettify":false}` |
| Cancel | `{"type":"cancel","id":"123"}` |
| Result | `{"type":"result","id":"123","result":"Hello!"}` |
| Error | `{"type":"error","id":"123","error":"busy"}` |

Modes are `de-en`, `en-de` and `fix-de`. The server limits messages to 128 KiB and runs up to two translations at once with a 90-second deadline. It does not save translation history or log submitted text. Each submission goes to Anthropic via the server’s Claude Code account and counts against its usage.

### nixpi deployment

The `quick-translator` and `quick-translator-https` systemd units are managed in `nagy135/nix-hosts`. The server runs as `infiniter` on `127.0.0.1:18786`. Tailscale Serve handles HTTPS and WSS on port 8446. The root-owned environment file `/var/lib/quick-translator/server.env` contains `TRANSLATOR_TOKEN` and has mode 0600. Keep it outside Git and the Nix store.

To update the backend binary with the units already installed, run from the project root.

```sh
(cd server && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -o quick-translator .)
scp server/quick-translator root@nixpi.tail6650cb.ts.net:/var/lib/quick-translator/server.new
ssh root@nixpi.tail6650cb.ts.net 'cd /var/lib/quick-translator && chmod 755 server.new && mv server.new server && systemctl restart quick-translator && systemctl is-active quick-translator quick-translator-https'
```

## Install on macOS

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

### Keyboard

| Key | Action |
| --- | --- |
| Tab | Cycle English → German, German → English, German → German 🔧 |
| Shift+Tab | Toggle Prettify |
| Return | Submit and automatically copy the result |
| Shift+Return | Insert a line break |
| Command+Return | Copy the result again |
| Command+H | Open or close history while the translator has focus |
| Escape | Cancel any pending request, dismiss the panel and return focus to the previous app |

While history is open, use Command+F to search and ↑ / ↓ to select. Command+C copies the selected result (or the draft if there is no result). Shift+Command+C copies the original. Return restores the selection. Escape closes history and keeps your current draft.

The Mac panel opens in English → German every time. Press Tab once for German → English or twice to correct German. Switching modes keeps your draft. Dismissing the panel saves unfinished text in history and clears the editor. Prettify starts off and keeps its setting until the app quits.

With Prettify off, translations stay close to the source. Fix German makes minimal spelling, punctuation and grammar corrections. With Prettify on, Claude also smooths the wording. Fix German underlines changed words for short texts. Underlines stay out of the clipboard.

### How it works

Each submission runs the installed Claude Code CLI with `--model sonnet --effort low` using its existing login. This requires an internet connection and sends the submitted text to Anthropic. Usage counts against your account. The app passes text through standard input, disables tools, and requests no session persistence. It never reads the clipboard automatically.

Editing the input, changing settings or dismissing the panel cancels a pending translation. Failed, canceled and incomplete responses leave the clipboard alone. Review the result before pasting important text.
