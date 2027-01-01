<p align="center">
  <img src="assets/app-icon-rounded.png" alt="DriveVerse app icon" width="112">
</p>

<h1 align="center">DriveVerse</h1>

<p align="center">
  English | <a href="README.zh-CN.md">简体中文</a>
</p>

<p align="center">
  <a href="https://github.com/Domgur0/driveverse/actions/workflows/ci.yml"><img src="https://github.com/Domgur0/driveverse/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

<p align="center"><strong>Live, time-synced song lyrics on your lock screen, Dynamic Island, CarPlay, in-app — and in a floating Picture-in-Picture bar — for whatever you're already playing in Apple Music or Spotify.</strong></p>

<p align="center">
  <img src="assets/demo.gif" alt="DriveVerse showing synced lyrics advancing on the iPhone lock screen" width="300">
</p>

<p align="center"><em>Lyrics advancing live on the lock screen. The same Live Activity mirrors onto CarPlay on iOS 26. (<a href="assets/demo.mp4">watch the clip</a>)</em></p>

<p align="center">
  <img src="assets/screenshots/home.png" alt="DriveVerse home: now playing with the current lyric" width="200">
  <img src="assets/screenshots/lyrics.png" alt="Full-screen synced lyrics" width="200">
  <img src="assets/screenshots/settings.png" alt="DriveVerse settings" width="200">
</p>

<p align="center"><em>Screenshots are from the upstream version; the current build adds more sources, translation/romanization, a diagnostics page, settings backup and Picture-in-Picture lyrics.</em></p>

DriveVerse watches whatever song is playing, finds the synced lyrics for it, and shows the current line (plus the one coming up) on your lock screen, Dynamic Island and CarPlay via a Live Activity, in a full-screen in-app view, and in a floating Picture-in-Picture lyric bar over other apps. You keep using Apple Music or Spotify exactly like you always do. DriveVerse just rides along and puts the words on screen.

It doesn't play any music of its own, it isn't a full CarPlay app, and it never touches your playback. It only reads what's playing and shows the lyrics.

> **A note on lyrics and copyright.** Lyrics come from several third-party sources — QQ Music, Kugou, LyricsPlus (Apple Music proxy), AMLL/Melisma, LRCLIB, NetEase, Musixmatch, Better Lyrics, Spicy Lyrics (own client key), an optional Spotify Web Player credential — plus local `.lrc` files. That's fine for a personal app you build and run yourself, which is exactly what this is. It is *not* okay for the App Store without proper licensed lyrics providers, so please don't ship it there. Lyrics are cached only on your device, for 30 days at most.

---

## Features

### Playback sources
- **Apple Music** — read locally via MediaPlayer (`MPMusicPlayerController`), instant and exact.
- **Spotify** — read through the Web API (`currently-playing`, OAuth with PKCE). Polling interval 3–10 s (default 5 s).
- **Automatic arbitration**: Apple Music wins whenever it is playing; otherwise a playing Spotify track is used. You can pin a source in Settings.

### Lyrics sources (11 online sources + local `.lrc`)

| Source | Notes | Config |
|---|---|---|
| QQ Music | Synced/plain lyrics; strong Chinese and J-pop catalogue | None |
| Kugou Music | Synced LRC | None |
| LyricsPlus | Apple Music word-by-word proxy, 3 mirrors with fallback | None |
| AMLL (Melisma) | Word-timed community lyrics, keyed by Spotify track ID | Needs a Spotify track ID |
| Local `.lrc` files | `Documents/Lyrics` folder (Files app) or manual import | None |
| LRCLIB | Public community database | None |
| NetEase Music | Search + lyric web endpoints, with translation/romanization tracks | None |
| Musixmatch | Desktop web API with a short-lived guest token | None |
| Spotify (Private API) | Spotify's own synced lyrics via the Web Player endpoint | `sp_dc` cookie or Bearer token |
| Better Lyrics | Kugou-backed mirror; uncached queries may need a key | Optional |
| Spicy Lyrics | Line/syllable-timed catalogue | Own client key (`sl_pk_…`) |

### Source management
- **Enable/disable** each provider and **reorder** them: tap **Edit** and drag, or use the ↑/↓ buttons. A **Reset** button restores the default order.
- **Parallel racing** (default on): Tier 1 (QQ Music, Kugou, LyricsPlus, AMLL) is queried together; the highest-priority provider that returns synced lyrics wins. Rate-limited/restricted sources (LRCLIB, NetEase, Musixmatch, Spotify, Better Lyrics, Spicy) are only queried as a fallback when Tier 1 has no synced lyrics. Turn it off to query providers one at a time in list order.
- **Query variants**: original title/artist first, then Traditional→Simplified variants, each also with a cleaned form (brackets, `feat.`, subtitle dashes removed).
- **Cache**: local disk cache, hits kept 30 days, misses retried after 24 hours. Clearing the cache is available in Settings.

### Translation and romanization
- **Line-level translation** as a secondary line, when the provider returns one (QQ `trans`, NetEase `tlyric`, Spicy `TranslatedText`).
- **Romanization** as a secondary line: NetEase's `romalrc` track first, otherwise local transliteration (Han → pinyin, kana → romaji). Pure-Latin text is left alone.
- Both are toggles in **Settings → Lyrics playback**: translation is on by default, romanization is off by default.

### Lyric timing offset
- Global offset **−3000 ms … +3000 ms** in **50 ms** steps; positive values make lyrics appear earlier. Applied to line lookup and line progress only — the reported position and track progress stay on the real playback clock.

### Manual lyrics
- Search every enabled network provider by title/artist for the current track, pick a result, and it becomes a per-track **override** that wins over cache and providers.
- Import a local `.lrc` file (file picker); **Restore automatic lyrics** removes the override. Overrides are stored locally in Application Support.

### Provider diagnostics
- **Settings → Lyrics Providers → Lyrics diagnostics** shows the current track, current source, lyrics state, providers that were tried, and a list of recent per-provider attempts with outcome (found / not found / failed), error detail (e.g. `HTTP 500`, `URLError -1001`), query and duration. Records are in-memory only and can be cleared.

### Display surfaces
- **In-app full-screen lyrics** with translation/romanization sub-lines, a source capsule in the toolbar and a search button for manual lyrics.
- **Home hero card** showing the current line, translation/romanization and next line.
- **Live Activity** on the lock screen and Dynamic Island, mirrored onto **CarPlay** on iOS 26 (the Live Activity is the CarPlay experience — no CarPlay entitlement or templates).
- **Floating Picture-in-Picture lyrics**: a dark, compact 5:1 bar over other apps showing only the current line plus its translation (or the next line), with an optional single-line mode. Closing the window turns the toggle off. Uses the `audio` background mode to keep running.

### Drive Mode
- Keeps DriveVerse alive in the background with a low-power location session so Live Activity / CarPlay lyrics keep updating. Locations are discarded immediately and never stored.
- Two Shortcuts actions, **Start Drive Mode** and **Stop Drive Mode**, let a CarPlay automation turn it on/off automatically. The same steps are inside the app: **Settings → Drive Mode & battery → Start automatically with CarPlay**.

### Language
- In-app language picker in **Settings → Language**: Follow System / 简体中文 / English. System permission prompts and Siri shortcut phrases still follow the system language.

### Backup and restore
- **Settings → Backup** exports a versioned JSON with source order and switches, language, timing offset, translation/romanization toggles, poll interval, pinned source and manual lyric overrides.
- Importing restores them. **Credentials (Spotify login token, `sp_dc` / Bearer token, Spicy key) are stored in the Keychain and never exported.**

---

## How it works

```
Apple Music ──(MediaPlayer, ~1s)──┐
                                  ├─► source arbitration ─► SyncEngine ─► LyricsPosition
Spotify ──────(Web API poll)──────┘        │                 ▲                 │
                                           ▼                 │                 ├─► in-app UI (lyrics screen / hero card)
                               LyricsService: override → cache → local .lrc    ├─► Live Activity (lock screen / Dynamic Island / CarPlay)
                                           │                 │                 └─► Picture-in-Picture bar
                                           ▼                 │
                               enabled providers (tiered parallel racing) ─────┘
```

- **Which source wins:** if Apple Music is playing, it's used (local and exact). Otherwise a playing Spotify track is used. You can pin a source in Settings.
- **Staying in sync:** between updates, the app estimates the playback position and finds the matching lyric line. If you skip or seek, it notices and snaps to the right line. The timing offset nudges line lookup only.
- **Lyrics lookup order:** manual override → disk cache → local `.lrc` → enabled providers (parallel or sequential). Misses are cached for 24 h, hits for 30 days.
- **CarPlay:** iOS 26 automatically mirrors the lock-screen Live Activity onto the car screen. There's no CarPlay entitlement and no CPTemplate code here — the Live Activity *is* the CarPlay experience.

## Requirements

- An iPhone running **iOS 26** (Apple Music detection and Live Activities need real hardware — the Simulator can't do it).
- **Xcode 26** to build it.
- A free or paid Apple Developer account to sign the app onto your phone.
- A **Spotify** account only if you want Spotify playback support (Apple Music works without it).
- Picture-in-Picture needs a device that supports it; the floating bar is started from the foreground.

## Setup

### 1. Get the code and open it

```bash
git clone https://github.com/Domgur0/driveverse.git
cd driveverse
```

The Xcode project is checked in, so you can open `DriveVerse.xcodeproj` directly. (If you ever change which files exist, regenerate it with `./scripts/generate.sh`, which needs `brew install xcodegen`.)

### 2. Spotify Client ID (optional)

The build needs this file to exist (the Xcode project references it as a resource):

```bash
cp DriveVerse/Resources/Secrets.example.plist DriveVerse/Resources/Secrets.plist
```

You do **not** have to put a real Client ID in it. **Settings → Spotify → Spotify Client ID** lets you paste your ID and tap **Save Client ID**; it is stored in the app's preferences on the device (it is a public identifier, not a secret) and overrides the built-in value, so a pre-built IPA can connect Spotify without rebuilding. Saving the ID only enables the Connect button: tap **Connect Spotify** (or **Connect** on the home screen) and finish the Spotify login before playback can be read.

To create an ID:

1. Go to the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and create an app.
2. Add `driveverse://callback` as a **Redirect URI**.
3. Copy the **Client ID** (there's no client secret — this uses PKCE).

`Secrets.plist` is gitignored, so a baked-in ID never gets committed. The Client ID is not included in settings backups.

### 3. Sign and run

Copy the example local config and fill in your own values:

```bash
cp Config/Local.example.xcconfig Config/Local.xcconfig
```

Then edit `Config/Local.xcconfig` and set:

- `DEVELOPMENT_TEAM` — your Apple Developer team ID (Xcode → Settings → Accounts, or developer.apple.com → Membership details).
- `BUNDLE_ID_PREFIX` — your own prefix, e.g. `com.yourname`.

**You'll need your own bundle identifier.** Bundle IDs are globally unique, and the one in this repo is already registered, so signing will fail with "cannot be registered to your development team" until you change it. The prefix you set is used for both the app and the widget (which must stay a child of the app ID).

`Local.xcconfig` is gitignored — no project edits and no regeneration needed. Plug in your iPhone, pick the **DriveVerse** scheme, and hit Run.

### 4. First-launch permissions

- **Media & Apple Music** — needed to see what Apple Music is playing.
- **Live Activities** — turn on **More Frequent Updates** under Settings → DriveVerse → Live Activities, or the lyrics stop updating after about 30 seconds in the background.
- **Location (While Using)** — asked the first time you turn on Drive Mode. It's how the app stays awake in the background. Say yes to the "Always" upgrade later only if you want the hands-free CarPlay automation.
- **Picture in Picture** — only needed when you enable floating lyrics; the system PiP window can be closed with its own button.

### CI and the unsigned IPA

- `.github/workflows/ci.yml` runs the core unit tests on `macos-15` and a simulator build on `macos-26` (`CODE_SIGNING_ALLOWED=NO`).
- `.github/workflows/unsigned-ipa.yml` builds an **unsigned IPA** on every push to `main` (or manually via **Actions → Unsigned IPA → Run workflow**). Download it from the workflow run's **Artifacts** section (`DriveVerse-unsigned-ipa.zip`), unzip to get `DriveVerse-unsigned.ipa`, then sign it yourself — e.g. Sideloadly with a free Apple ID (7-day expiry), zsign with a certificate, or Xcode/AltStore on a Mac. The IPA includes the widget extension and is not installable as-is.

## Using it in the car

1. Connect your phone to CarPlay and play something in Apple Music or Spotify.
2. Open DriveVerse and turn on **Drive Mode**.
3. When a song with synced lyrics plays, the lyrics tile shows up on the car screen (and your lock screen and Dynamic Island).

### Turn it on automatically when you get in

1. Open the **Shortcuts** app → **Automation** → **+**.
2. Pick **CarPlay** → **Connects** → **Run Immediately** → add the **Start Drive Mode** action.
3. Make a second one: **CarPlay** → **Disconnects** → **Run Immediately** → **Stop Drive Mode**.

The same steps are inside the app: **Settings → Drive Mode & battery → Start automatically with CarPlay**.

### Why Drive Mode needs to exist

iOS freezes apps a few seconds after you lock the phone or switch away, which would freeze the lyrics too. Drive Mode keeps DriveVerse running using a very low-power background location session (rough, city-block-level accuracy — the location is thrown away instantly and never stored or sent anywhere).

Why location and not the old "play silent audio" trick? Because iOS specifically blocks apps from updating Live Activities when the only reason they're awake is playing background audio. A location session is the same approach navigation apps use, and it's the one that actually lets the lyrics keep updating. It does use some battery, which is why Drive Mode is a manual toggle.

## Floating lyrics (Picture in Picture)

- Enable **Settings → Lyrics playback → Floating lyrics (Picture in Picture)** while the app is in the foreground.
- A dark rounded bar (5:1 video, 960×192 rendered) floats over other apps and can be dragged anywhere, e.g. above the dock. It shows only two lines: the current line and its translation (or the next line when there is no translation / translation is off). Turn on **Single-line floating lyrics** under **Settings → Lyrics playback** to show only the current line with larger text.
- Closing the PiP window with its X turns the setting off; turning the setting off stops the window.
- It runs a silent, looped audio session (`.playback`, `.mixWithOthers`) so PiP keeps updating in the background; the `audio` background mode is enabled in Info.plist. Play/pause controls on the PiP window never touch your music.
- This is the same approach other iOS lyric apps use (Lyricify Mobile's desktop lyrics are also Picture-in-Picture on iOS 15+).

## Settings reference

| Section | What's there |
|---|---|
| Language | Follow System / 简体中文 / English |
| Source | Automatic / Apple Music / Spotify pin |
| Lyrics playback | Timing offset (−3 s … +3 s, 50 ms), Show lyric translation, Show lyric romanization, Floating lyrics (Picture in Picture) |
| Lyrics | **Lyrics Providers** subpage (reorder by drag in Edit mode or ↑/↓, enable/disable, Parallel Racing, Reset to default, Spotify Web Player credential, Spicy Lyrics key, Lyrics diagnostics), Clear lyrics cache |
| Spotify | Spotify Client ID (save/clear), Poll interval 3–10 s, Disconnect |
| Drive Mode & battery | Start automatically with CarPlay guide |
| Backup | Export settings / Import settings |
| About | Version, source links |

## Privacy

Everything stays on your phone. There's no backend, no account, and no analytics.

- Song info is read locally (Apple Music) or from your own Spotify account over HTTPS.
- Only the basic track details (title, artist, album, length) are sent to the enabled lyrics providers to look up lyrics.
- Spotify login token, Spotify Web credential (`sp_dc` / Bearer) and the Spicy Lyrics key are stored in the iOS Keychain.
- The Spotify Client ID (a public identifier) is stored in the app's preferences on the device.
- Lyrics are cached on disk for up to 30 days. Settings → Clear lyrics cache wipes them. Manual overrides live in Application Support.
- Drive Mode's location fixes are discarded immediately — nothing is saved or transmitted.
- Lyric romanization happens on the device; provider diagnostics are in-memory only.
- Settings backups never include credentials.

## Running the tests

There's a full unit test suite (Swift Testing). In Xcode, press **Cmd-U**. From the command line:

```bash
./scripts/test.sh
```

It covers lyric parsing (including translation/romanization merging), title/artist matching and Traditional→Simplified variants, the sync engine and timing offset, the LRCLIB/QQ/Kugou/NetEase/Musixmatch/AMLL/Spicy clients, the on-disk cache, manual overrides, settings backup, Spotify auth (PKCE, token refresh, response parsing), source arbitration, lyric romanization, provider diagnostics, Picture-in-Picture content/rendering, and the Live Activity update logic.

## Known limitations

- Without Drive Mode on, updates stop shortly after the app goes to the background. That's expected — Drive Mode is the fix.
- Spotify position is polled every few seconds, so a seek in Spotify can take a moment to catch up. Apple Music is instant.
- DriveVerse can't control playback (it's just watching), so the lyrics view is display-only by design.
- If no enabled provider has the song, you'll see "No lyrics found" plus the list of providers that were tried. Misses are re-checked the next day; hits are cached.
- QQ Music, Kugou, NetEase, Musixmatch, Better Lyrics, AMLL and Spicy are unofficial/undocumented endpoints and can rate-limit or break; LRCLIB and LyricsPlus are more stable. Better Lyrics may need a key for uncached queries; Spicy Lyrics needs its own client key; the Spotify provider needs an `sp_dc` / Bearer credential.
- Translation is only available from providers that return one (QQ, NetEase, Spicy); romanization falls back to local transliteration.
- Picture-in-Picture must be started from the foreground, its aspect ratio is fixed by the rendered video (5:1), and its play/pause controls do not control playback. The silent audio + `audio` background mode is fine for personal sideloading but would be questioned in App Store review.
- There's no dedicated CarPlay dashboard widget yet — the Live Activity covers the driving experience.
- The app is dark-only by design — the whole UI is built around the Night Drive palette, so Light Mode isn't offered.
- This is a personal-use app; do not distribute it without licensed lyrics providers.

## How the project is organized

```
Config/                 Shared xcconfig build settings (Base.xcconfig + your gitignored Local.xcconfig)
DriveVerse/
├── App/                Entry point, AppModel, language picker, Drive Mode shortcuts, demo mode
├── Core/
│   ├── Auth/           Spotify OAuth (PKCE, Keychain), Spotify Web credential store
│   ├── Backup/         Versioned settings backup (no credentials)
│   ├── Format/         Display helpers (time formatting)
│   ├── KeepAlive/      Drive Mode background location session
│   ├── Lyrics/         LyricsService, provider clients (QQ, Kugou, LyricsPlus, AMLL, LRCLIB, NetEase,
│   │                   Musixmatch, Better Lyrics, Spotify, Spicy, local .lrc), matcher, parser, cache,
│   │                   manual overrides, diagnostics, transliterator
│   ├── NowPlaying/     Apple Music + Spotify sources and which one to trust
│   ├── PiP/            Picture-in-Picture floating lyrics (renderer, silent audio, controller)
│   ├── Setup/          What the Home setup card checks
│   └── Sync/           Sync engine + lyric timing offset
├── LiveActivity/       The lyrics tile shown on CarPlay / lock screen / Dynamic Island
├── Features/
│   ├── Home/           The home screen and its cards
│   ├── LyricsView/     Full-screen synced lyrics + manual lyrics search sheet
│   ├── Settings/       Settings, Drive Mode guide, diagnostics, backup document
│   └── Shared/         Night Drive palette and shared view bits
└── Resources/          Assets, Info.plist, Secrets files, zh-Hans.lproj localization
DriveVerseWidgets/      Live Activity + Dynamic Island UI
DriveVerseTests/        The test suite
```

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). `Package.swift` is a helper so the core logic can be tested on a Mac without a device.

## Built with

Swift, SwiftUI, ActivityKit, WidgetKit, MediaPlayer, AVKit/AVFoundation (Picture in Picture), Core Location, and Security (Keychain). No third-party libraries. Lyrics by the enabled providers (see Settings → Lyrics Providers).

## Credits & License

- Fork of [praveetgupta/driveverse](https://github.com/praveetgupta/driveverse).
- Multi-source lyrics architecture and several provider clients were adapted from [b4mbo-o/driveverse](https://github.com/b4mbo-o/driveverse).
- The code is released under the [MIT License](LICENSE) — use it, fork it, learn from it. Note that this applies to the app's own code only, not to any song lyrics, which belong to their respective owners and are fetched from the enabled providers for personal use.
