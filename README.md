# Widget 4.0 — Universal desktop widgets

**Release candidate 2 (`4.0.0-rc.2`) — not yet a verified stable release.**

Native macOS and Windows widgets with system-wide music playback integration. The original Widget 3.1.1 stable macOS tag remains the recovery baseline; 3.2.0 was functionally tested on one Mac. This release candidate combines reconstructed Alpha 1 and Alpha 2 sources, not a fresh clone of the private repository.

## Features and limits

| Feature | macOS | Windows |
|---|---|---|
| Desktop clock and music | Existing native AppKit | WPF clock and player |
| Spotify, Apple Music, browser players | System Now Playing plus Music.app fallback | GSMTC compatible sessions |
| AirPlay receiver | Existing macOS backend | Optional external ShairportQt receiver through GSMTC; native test pending |
| Title, artist, artwork, transport, seek | If exposed by player | If exposed by player |
| Timed lyrics | Apple Music local TTML, LRC, optional LRCLIB | LRC, enhanced LRC, absolute-clock TTML import, optional LRCLIB |
| Customization | Existing per-widget editor | Global font, text scale, colors, opacity, post-drag snapping |
| Desktop position and resize | Existing editor and direct controls | Drag handle, resize grip, position lock |
| Lock screen | Existing read-only private SkyLight integration | Not supported on secure Windows lock screen |
| Persistence | Existing skin store and cache | Local JSON, last-good settings, track/artwork cache |
| Other widget kinds | Existing macOS types | Not ported yet |

Spotify, JioSaavn, YouTube Music and other players depend on the OS session's available metadata/commands. Browser media may identify the browser, not the website. macOS remote sessions currently require a finite known duration. No promise of lyrics for every track, automatic word timing for all tracks, or universal player support. Windows has not been compiled or run in the preparation environment.

## Build and use on macOS

Use the macOS 26 SDK at `/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` for the local installer. Install Homebrew's `media-control` separately for third-party system sessions and AirPlay. The existing app identifier `local.sam.widgetstudio.v2`, executable name and settings directory are unchanged.

```sh
brew install media-control
bash tests/run-portable.sh
bash upgrade.sh
```

The upgrade backs up the installed app and settings before compiling and replacing the app; its launch check is not a functional test. To build without installing (using the active Xcode SDK if the fixed SDK is absent):

```sh
WIDGET_PACKAGE_DIR="$PWD/dist" WIDGET_ARCH=arm64 bash install.sh
# For Intel, substitute WIDGET_ARCH=x86_64; test on an Intel Mac.
```

Use the menu bar grid icon to edit widgets, enable login, view health or refresh. Lock-screen editing is through unlocked preview; do not modify authentication. See `docs/MACOS-LEGACY.md` for earlier behavior and `ALPHA1.md` for the media backend.

## Build and use on Windows

Install .NET 10 SDK and run from the repository root in PowerShell:

```powershell
dotnet run --project windows/tests/MediaMath.Tests.csproj -c Release
dotnet build windows/Widget.Windows/Widget.Windows.csproj -c Debug
dotnet run --project windows/Widget.Windows/Widget.Windows.csproj
.\windows\build.ps1 -Runtime win-x64
```

For ARM64 use `win-arm64`. Keep the entire published folder together. The tray menu includes appearance, position lock, launch at login, lyrics import and diagnostics. This is an unpackaged WPF application, not an MSI installer. Settings are in `%LOCALAPPDATA%\Widget`.

## Windows AirPlay receiver setup

Widget does not implement AirPlay audio transport itself. Install [ShairportQt](https://github.com/Frank-Friemel/ShairportQt/releases) separately for your Windows architecture. Enable its integrated system media controls (SMTC), choose a receiver name and password, and connect your iPhone to that receiver from its AirPlay audio output menu on a trusted local network. Widget uses the existing GSMTC backend to follow the receiver when it is selected as the active playing session. Use Widget > AirPlay receiver setup to open the upstream downloads page. If the receiver's system identifier is opaque, use Label current session as AirPlay; this is only a display label, not a change in routing. Clear custom AirPlay label resets it.

Do not disable Windows security or open public network firewall access. If the receiver is blocked, use a trusted signed alternative that exposes SMTC or stop. The companion is not bundled, installed or started automatically. The receiver determines iOS compatibility, audio reception, available metadata, timeline and transport commands. Seek and timed lyrics require a usable timeline. Actual audio reception and commands have not been tested here. See the upstream GPL-3.0 project for its licensing and release details.

## Windows word-level lyrics

Use the tray's Import timed lyrics (LRC / TTML) while the correct track is selected. Enhanced LRC uses `[mm:ss.xx]` at line start and `<mm:ss.xx>` before each timed fragment, optionally with a closing timestamp. TTML supports absolute clock-time `p` begin/end and direct `span` begin/end. Relative time, nested timed containers, frame/tick timing and complex translations are not supported. Unsupported span timing falls back to a plain timed line when its line timing is supported. The current word is bold and underlined; gaps and explicit ends are respected. Imported lyrics are stored locally by track identity. Use lyrics you have permission to use. Synthetic example files are in `docs/examples/`.

## Lyrics and privacy

Online lyrics are **off by default**. Enable from macOS Settings in the Widget menu or the Windows tray after reviewing the prompt. When local matching lyrics are missing, Widget requests title, artist, album and duration from [LRCLIB](https://lrclib.net/docs). No music-service credentials are sent. Requests use HTTPS with a timeout; metadata must match and duration must be within two seconds. Incomplete metadata or unavailable lyrics fall back without stopping playback. Online results are held in memory; on macOS the existing last-rendered-line persistence may retain a line locally. Disable the option to discard online results from active memory and prevent new lookups; already started requests may finish. Local LRC import remains available. Windows can highlight exact word intervals from imported enhanced LRC or supported TTML. Standard LRCLIB results are usually line-timed; Widget never invents word timing. No song lyrics or personal caches should be committed to the repository.

## Build automation and release

`.github/workflows/macos.yml` and `windows.yml` compile/package arm64 and Intel/x64 builds, and run platform-portable tests. GitHub-hosted builds are not proof of live desktop, lock screen, or media behavior. Artifacts are ad-hoc signed on macOS unless a signing identity is configured and are not notarized; Windows builds are unsigned. Do not instruct users to disable OS security. For public release, arrange appropriate signing/notarization, license review, and native tests.

See `docs/TEST-REPORT.md` and `docs/RELEASE-CHECKLIST.md`. `scripts/publish-rc.sh` publishes a private-repository prerelease only after successful Actions runs for the exact pushed commit. It does not promote `main` or label the app stable.

## Acknowledgements

The source retains MIT notices for SkyLightWindow and the Apple Music lyrics reader/parser. The existing project license itself has not been selected; third-party notices do not grant a license to the whole project. `media-control` is an external dependency, not bundled. Review licenses and distribution rights before public release.
