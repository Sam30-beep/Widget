<div align="center">

# Widget

**Your desktop. Your way.**

Native desktop customisation, universal music controls and synchronised lyrics for macOS and Windows.

[![Release](https://img.shields.io/badge/release-4.0.0--rc.2-69483b)](https://github.com/Sam30-beep/Widget/releases/tag/v4.0.0-rc.2)
[![macOS](https://img.shields.io/badge/macOS-Swift%20%2B%20AppKit-555555)](#macos)
[![Windows](https://img.shields.io/badge/Windows-C%23%20%2B%20WPF-0078d4)](#windows)
[![Status](https://img.shields.io/badge/status-release%20candidate-orange)](#testing-and-release-status)

[Download](#downloads) · [Features](#features) · [Installation](#installation) · [Build from source](#build-from-source) · [Report a bug](https://github.com/Sam30-beep/Widget/issues)

</div>

## About

Widget is a native personalisation utility designed to make your computer feel like your own. Create a minimal desktop with clocks, music, lyrics and other widgets, customise the appearance, and control compatible media players without constantly opening their windows. On macOS, Widget also offers experimental display-only lock-screen widgets while preserving the system's wallpaper and authentication interface.

The project began as SAM Widget Studio for macOS and evolved into Widget, a native cross-platform application. It uses separate platform implementations rather than forcing one interface or media API onto both operating systems.

**Current release: 4.0.0-rc.2 (Universal Media Edition).** The maintainer reported 15/15 functional checks passing on their Apple Silicon Mac, and GitHub Actions builds were reported successful for both platforms. Windows live testing, Intel Mac live testing and production signing remain outstanding. This is a pre-release, not a guarantee of compatibility with every system.

## Downloads

Choose the package matching your operating system and processor. All four archives were published with [Widget 4.0 RC2](https://github.com/Sam30-beep/Widget/releases/tag/v4.0.0-rc.2).

| Operating system | Architecture | Package |
| --- | --- | --- |
| macOS | Apple Silicon (M-series) | [Download Widget-macos-arm64.zip](https://github.com/Sam30-beep/Widget/releases/download/v4.0.0-rc.2/Widget-macos-arm64.zip) |
| macOS | Intel | [Download Widget-macos-x86_64.zip](https://github.com/Sam30-beep/Widget/releases/download/v4.0.0-rc.2/Widget-macos-x86_64.zip) |
| Windows | Intel / AMD (x64) | [Download Widget-win-x64.zip](https://github.com/Sam30-beep/Widget/releases/download/v4.0.0-rc.2/Widget-win-x64.zip) |
| Windows | ARM64 | [Download Widget-win-arm64.zip](https://github.com/Sam30-beep/Widget/releases/download/v4.0.0-rc.2/Widget-win-arm64.zip) |

[All releases](https://github.com/Sam30-beep/Widget/releases) · [RC2 source tree](https://github.com/Sam30-beep/Widget/tree/v4.0.0-rc.2) · [Original macOS 3.1.1 stable release](https://github.com/Sam30-beep/Widget/releases/tag/v3.1.1)

macOS packages are ad-hoc signed and not notarised; Windows packages are unsigned portable applications, not MSI installers. The Windows archives include the .NET runtime. Only download from the official repository; if your operating system blocks the app, do not disable its security protections.

## Features

| Capability | macOS | Windows |
| --- | --- | --- |
| Clock and date | Yes | Yes |
| Now Playing, artwork and timeline | Yes | Yes |
| Apple Music, Spotify and compatible browser sessions | Yes | Yes |
| Play, pause, previous, next and seeking | Player-dependent | Player-dependent |
| Automatic active-source detection | Yes | Yes |
| Online synchronised lyrics (opt-in LRCLIB) | Yes | Yes |
| Imported timed lyrics | LRC | LRC, enhanced LRC, supported TTML |
| Word-level highlighting | Compatible Apple Music cached TTML | Imported genuine word timing |
| iPhone AirPlay | Native macOS receiver + media-control | Optional ShairportQt companion |
| Drag, resize and position lock | Yes | Yes |
| Fonts, colours and opacity | Per-widget editor | Global appearance settings |
| Alignment and snapping | Smart guides and presets | Basic post-drag snapping |
| Saved layouts and recovery | Yes | Yes |
| Launch at login | Yes | Yes |
| Clock, date, battery, storage, weather, calendar, photo, text widgets | Yes | Clock/date and music only |
| Lock-screen widgets | Experimental; display-only | Not supported on secure Windows lock screen |
| Menu bar / system tray | Yes | Yes |
| System Health diagnostics | Yes | Yes |

Features are implemented in the RC2 source unless explicitly marked unsupported; Windows runtime behaviour is still unverified. Compatible media sessions do not guarantee support for every player, song or playback command.

### Universal media engine

Widget follows the active media session and displays available title, artist, album, artwork, playback state and progress. It routes explicit transport commands to the selected source, checks supported capabilities and rejects stale commands where possible. It can retain the last displayed track when a player closes. A cached display does not indicate live playback.

Supported integration targets include Apple Music, Spotify, JioSaavn, YouTube Music, Amazon Music, SoundCloud and other music or browser applications that publish compatible system media sessions. Browser sessions may identify the browser rather than the service. No separate streaming-account login is required by Widget. The user must have access to playback in the actual media application.

On macOS, local Music.app remains a native fallback and third-party sessions use `media-control`. A finite known duration is currently required for those remote sessions. On Windows, GSMTC can display metadata from unknown-duration streams, but seeking is disabled. A player may omit artwork, metadata or particular controls. Simultaneous players, AutoMix transitions and rapid source changes may produce short delays.

## Installation

### macOS

**Requirements:** macOS 13 or later is the declared build target; actual runtime testing was on one newer Apple Silicon Mac. Compatibility on all older versions and Intel hardware is not established. Homebrew's `media-control` is required for non-Music system sessions and AirPlay metadata/control.

1. Download the correct macOS ZIP. Run `uname -m` in Terminal if unsure: `arm64` is Apple Silicon; `x86_64` is Intel when running natively.
2. Extract the ZIP and move `Widget.app` to your user's `Applications` folder (`~/Applications`). Keep the app there if using launch at login.
3. Launch Widget and look for its four-square icon in the menu bar. It is a menu bar utility, not a conventional Dock-based app.
4. To enable universal media support, install Homebrew if needed using its [official instructions](https://brew.sh/), then run:

```bash
brew install media-control
```

5. Grant Apple Music Automation permission if macOS asks and you want local Music controls. Login items can be managed in System Settings → General → Login Items & Extensions.
6. For a fresh installation, the binary archive does not bundle the starter JSON layouts. Open **Widget → Edit Widgets…**, add widgets and choose **Apply & Save**. Alternatively, use the default layouts below. Existing layouts are retained.

#### Optional: install the starter layouts

Quit Widget first. These commands copy the default layouts from the exact RC2 source tag only if the corresponding local file does not already exist. They do not require a source build, but this optional command uses Python 3 to validate the downloaded JSON. If Python 3 is unavailable, use the editor import method instead.

```bash
/bin/bash <<'SETUP'
set -euo pipefail
config="$HOME/Library/Application Support/SAM Widget Studio V2"
mkdir -p "$config/Lyrics"
for skin in desktop lock; do
  if [[ ! -e "$config/$skin.json" ]]; then
    curl --fail --silent --show-error --location \
      "https://raw.githubusercontent.com/Sam30-beep/Widget/v4.0.0-rc.2/$skin.json" \
      -o "$config/$skin.json.download"
    python3 -m json.tool "$config/$skin.json.download" >/dev/null
    mv "$config/$skin.json.download" "$config/$skin.json"
  fi
done
open "$HOME/Applications/Widget.app"
SETUP
```

The raw source links require public access. If the repository is private, download the layout files from the authenticated RC2 source tree and import them using the editor instead. If a primary layout is damaged, use layout recovery rather than replacing it.

#### macOS controls

- **Edit Widgets…** — create, remove, import/export and style desktop widgets.
- **Edit Lock Screen…** — edit the unlocked lock-screen preview. Choose Done Editing Lock Screen when finished.
- **Show Desktop Widgets / Show Lock Screen Widgets** — independently enable or hide each layout.
- **Settings** — launch at login, lock preview, online lyrics and redundant music controls.
- **Troubleshooting** — System Health, Lock Widget Status, Refresh Widgets, Recover Layout Backup and diagnostic log.
- **Quit Widget** — exit the app.

Right-click a desktop widget for Edit Widget, Size, Lock/Unlock Position or Remove. The non-modal inspector previews appearance and geometry. Drag unlocked widgets, use the corner grip in custom resize mode, and use alignment guides or placement presets. Hold Option during dragging to bypass snapping. In the advanced editor, clock/date format strings, font weight, italic, spacing, text opacity, padding, background, corner radius, border and shadow are adjustable. The lyrics offset can compensate for timing differences. The calendar is a date display, not a calendar-account integration. For weather, enter `latitude,longitude`; the app uses Open-Meteo. Photos and text are supplied by the user.

#### macOS lock screen

Widget uses private SkyLight APIs to display read-only widgets during a locked session. It does not replace the password prompt, Touch ID or system wallpaper. Edit using the unlocked preview. The bottom-centre authentication region is reserved. Disable lock-screen widgets if the feature stops working after a system update. Private APIs are not a supported Apple extension mechanism and can change without notice. Widget lock-screen functionality is not available on Windows.

### Windows

**Requirements:** Windows 11 recommended; project target is Windows SDK 10.0.19041.0. Compatibility with older Windows 10 releases is not established. Choose x64 or ARM64 in Settings → System → About → System type.

1. Download and extract the correct Windows ZIP using Extract All.
2. Move the entire extracted folder to a permanent location such as `%LOCALAPPDATA%\Programs\Widget`. Do not move just `Widget.exe`: the other published files are required.
3. Launch `Widget.exe`. The clock/date and music widgets appear as independent WPF windows, with a system tray icon.
4. Use the tray menu to configure appearance, position locks, visibility, always-on-top, lyrics, startup and diagnostics. Drag using the widget heading and resize using the grip. Unlock positions first if necessary.
5. For startup, enable **Launch at login** only after choosing a permanent folder. No admin privileges or separate .NET installation are required for the self-contained package.

Windows does not currently anchor the windows to the Explorer desktop surface or offer the full macOS per-widget editor. It does not display overlays on the secure Windows lock screen.

## AirPlay from iPhone

### macOS receiver

Enable AirPlay Receiver in macOS System Settings where supported. Keep the devices on a trusted network and select the Mac from your iPhone's audio output selector. With `media-control` installed, Widget reads the available system Now Playing information and controls. The audio is received by macOS, not by Widget. iPhone lyrics are not transmitted as full timed documents; matching local or optional online lyrics are used instead.

### Windows receiver (optional)

Widget is not an AirPlay protocol implementation. To receive iPhone audio on Windows, install a compatible receiver separately, such as [ShairportQt](https://github.com/Frank-Friemel/ShairportQt/releases). It is not bundled, installed or started automatically by Widget.

1. Install a suitable receiver build from its upstream release page and configure its receiver name and password.
2. Enable integrated Windows system media controls (SMTC) if supported by the receiver.
3. On your iPhone, select that receiver in the AirPlay audio output menu while connected to a trusted local network.
4. Widget can follow the exposed Windows GSMTC media session. In the tray, choose **AirPlay receiver setup…** for the upstream page. If necessary, use **Label current session as AirPlay…**; this only changes identification, not routing. **Clear custom AirPlay label** resets it.

Receiver compatibility, artwork, timeline and transport support depend on the companion software and iOS version. Live Windows AirPlay testing is pending. Do not open firewall access to public networks or disable security protections. ShairportQt is a separate GPL-3.0 project.

## Synchronised lyrics

Widget supports timed lyrics without requiring streaming-account credentials:

| Source | Availability |
| --- | --- |
| Apple Music local lyric cache | macOS only; availability and format dependent |
| Local LRC | Both platforms |
| Enhanced LRC / supported absolute-clock TTML import | Windows; genuine word timing |
| LRCLIB online provider | Both platforms; opt-in, usually line-timed |

On macOS, open the lyrics panel in Music to help load compatible cached responses. In the editor select a lyrics widget and choose **Import lyrics…** to use a local LRC file. On Windows, select the correct song and use the tray's **Import timed lyrics (LRC / TTML)** option. Imported Windows lyrics are associated with the selected track.

Enable online lyrics in the macOS Settings submenu or Windows tray after reviewing the prompt. When local matching lyrics are unavailable, Widget queries [LRCLIB](https://lrclib.net/) over HTTPS using title, artist, album and duration. Results must match the track and duration; missing or mismatched results are not shown. Standard online results are normally line-timed. Widget does not invent word timestamps or guarantee lyrics for every song.

### Word-by-word timing formats

Ordinary LRC:

```lrc
[00:00.00]A new day begins
[00:03.00]We follow the morning light
```

Enhanced LRC (Windows):

```lrc
[00:00.00]<00:00.00>A <00:00.50>new <00:01.00>day <00:01.60>begins<00:02.20>
```

Supported TTML (Windows):

```xml
<tt xmlns="http://www.w3.org/ns/ttml">
  <body><div>
    <p begin="00:00:00.000" end="00:00:02.200">
      <span begin="00:00:00.000" end="00:00:00.500">A </span>
      <span begin="00:00:00.500" end="00:00:01.000">new </span>
      <span begin="00:00:01.000" end="00:00:01.600">day </span>
      <span begin="00:00:01.600" end="00:00:02.200">begins</span>
    </p>
  </div></body>
</tt>
```

Windows highlights the current timed word using bold and underline. Explicit word ends and gaps are respected. Relative, nested complex, frame/tick timing and complex translations are not fully supported; a compatible timed line can still be displayed. The examples above are original synthetic text, not commercial song lyrics. Use lyrics you have permission to use; do not commit song lyrics or private lyric caches.

## Architecture

```text
               Music applications / browsers / AirPlay
                                |
            +-------------------+-------------------+
            |                                       |
      macOS media-control                     Windows GSMTC
      + native Music fallback                system media sessions
            |                                       |
       source selection, playback state, capability checks
            |                                       |
       metadata / artwork / progress / timed lyrics
            |                                       |
      Swift + AppKit                            C# + WPF
      desktop + lock preview                    desktop + tray
            |                                       |
      JSON layouts and cache                   JSON settings and cache
```

The two native applications share feature specifications and user experience goals, not a single runtime library. macOS uses Swift, AppKit, CoreGraphics, IOKit, ServiceManagement, AppleScript and private SkyLight APIs for optional lock widgets. Windows uses C#, WPF, .NET 10 and Microsoft's GlobalSystemMediaTransportControlsSessionManager (GSMTC). Both use a local timed-lyrics pipeline and optional network lookup. Polling and rendering are throttled where appropriate, with sleep/wake recovery and track-specific caching. No identical performance or feature parity is implied.

## Source structure

The structure below refers to the `v4.0.0-rc.2` tag, not necessarily the default branch.

```text
Widget/
├── main.swift                       # macOS app, widgets, editor, lifecycle
├── AirPlay.swift                    # macOS system-media adapter
├── UniversalLyrics.swift            # LRC and online lyrics lookup
├── SkinStore.swift                  # validated layout persistence
├── AppleMusicLyrics/                # cached lyrics reader, TTML, models, logs
├── desktop.json                     # starter desktop layout
├── lock.json                        # starter lock layout
├── Widget.icns                      # macOS application icon
├── install.sh                       # compile/install or package macOS
├── upgrade.sh                       # backup and upgrade macOS
├── windows/
│   ├── Widget.Windows/
│   │   ├── App.xaml / App.xaml.cs   # native UI, media and persistence
│   │   ├── MediaMath.cs             # timeline helpers
│   │   ├── UniversalLyrics.cs       # LRC and online lookup
│   │   ├── WordLyrics.cs            # word timing and TTML
│   │   ├── ReceiverIntegration.cs   # companion receiver identification
│   │   ├── Widget.Windows.csproj
│   │   └── Widget.ico
│   ├── tests/                       # portable Windows-side assertions
│   └── build.ps1                    # self-contained Windows publish
├── tests/                           # portable Swift assertions
├── docs/                            # usage, test report, examples
├── scripts/publish-rc.sh             # release candidate publisher
└── .github/workflows/               # native compilation and packaging
```

## Build from source

Use the published RC2 tag for reproducible source instead of assuming `main` is the latest release.

```bash
git clone https://github.com/Sam30-beep/Widget.git
cd Widget
git switch --detach v4.0.0-rc.2
```

### macOS developer build

Install Xcode Command Line Tools and the macOS 26 SDK. The local installer expects `/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk`. If unavailable, the package-only mode can use the active Xcode SDK. Install `media-control` separately.

```bash
xcode-select --install  # if not already installed
brew install media-control
bash tests/run-portable.sh
```

Build a ZIP without touching the installed app:

```bash
WIDGET_PACKAGE_DIR="$PWD/dist" WIDGET_ARCH=arm64 bash install.sh
# Intel package: use WIDGET_ARCH=x86_64
```

To build and install locally with backup/rollback support instead:

```bash
bash upgrade.sh
```

`upgrade.sh` backs up the existing application, configuration and preferences where possible. It preserves existing skins, attempts rollback on failed startup and does not change the stable bundle identifier. Its process check is not a rendering or playback test. Ad-hoc re-signing may require renewed OS permissions.

### Windows developer build

Install Git and the .NET 10 SDK, then run PowerShell from the RC2 source root:

```powershell
winget install --id Microsoft.DotNet.SDK.10 -e
# Restart the terminal if dotnet is not on PATH.
dotnet --info
dotnet run --project .\windows\tests\MediaMath.Tests.csproj -c Release
dotnet build .\windows\Widget.Windows\Widget.Windows.csproj -c Debug
dotnet run --project .\windows\Widget.Windows\Widget.Windows.csproj
```

Publish a self-contained x64 folder:

```powershell
.\windows\build.ps1 -Runtime win-x64
.\windows\publish\win-x64\Widget.exe
```

For ARM64, substitute `win-arm64`. Keep the entire published folder together. A successful cross-architecture build is not evidence that the app has run on that architecture.

### CI and releases

[GitHub Actions](https://github.com/Sam30-beep/Widget/actions) contains native macOS and Windows workflows. The RC2 workflows run portable Swift and Windows timeline/lyrics assertions respectively and package arm64/x86_64 and win-x64/win-arm64 artifacts. Builds do not validate actual window rendering, native lock sessions or media playback.

For maintainers, publish only artifacts from successful workflows at the exact release commit. The original RC2 publisher had a workflow discovery/download issue; RC2 was published using verified artifact downloads and a draft release. Do not blindly rerun the old script for an existing tag. Review release assets, integrity and runtime evidence before publishing another version. See [release checklist](https://github.com/Sam30-beep/Widget/blob/v4.0.0-rc.2/docs/RELEASE-CHECKLIST.md).

## Data, privacy and recovery

Widget stores settings, media display state and caches on the local computer. It does not require a Widget account or music-service credentials. This source has no built-in analytics or telemetry upload. Network requests are used for enabled online lyrics (song title, artist, album and duration) and configured macOS weather (latitude and longitude). The services' own privacy policies apply. Online lyrics are off by default. Disabling them prevents new lookups; a request already in flight may finish. Online results are generally kept in memory, with macOS last-rendered-line persistence potentially retaining a line locally.

| Data | Location |
| --- | --- |
| macOS application | `~/Applications/Widget.app` |
| macOS settings/layouts/cache | `~/Library/Application Support/SAM Widget Studio V2/` |
| macOS preference domain | `local.sam.widgetstudio.v2` |
| macOS lyrics diagnostic log | `~/Library/Logs/SAM Widget Studio Lyrics/diagnostic.log` |
| macOS source-upgrade backups | `~/SAM-Widget-Backups/` |
| Windows settings, lyrics and artwork cache | `%LOCALAPPDATA%\Widget` |
| Windows optional startup | Current user's `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` value `Widget` |

The legacy macOS settings and executable names are intentional for upgrade compatibility. Layout recovery uses last-good copies; invalid primary layouts are not silently replaced. Back up your settings before upgrades. Diagnostic logs may contain song names, local paths or other information; redact private details before posting. Never commit personal settings, caches, credentials or downloaded commercial lyrics.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No desktop widgets on first Mac launch | Create widgets in Edit Widgets or import the starter layouts. Enable Show Desktop Widgets. |
| Mac menu bar icon not visible | Check Activity Monitor or `pgrep -fl SAMWidgetStudio`; launch the installed app. |
| Spotify / browser playback not detected on Mac | Install `media-control`, start playback, run `media-control get --no-artwork`, then refresh. |
| Music controls do not respond | Check the active source, player capabilities and macOS Automation permission. Refresh before retrying. |
| No lyrics / lyrics lag | Check metadata, cache availability or imported LRC/TTML. Enable online lyrics if desired. Try another song. Use lyrics offset on Mac if appropriate. |
| Windows AirPlay missing | Verify receiver audio playback and its SMTC exposure, then refresh Widget. The display label alone does not add a receiver. |
| No lock widgets | Enable the Mac lock option, inspect unlocked preview and System Health. OS updates may break private APIs. |
| Layout invalid | Use Recover Layout Backup on macOS or inspect Windows local settings after backing them up. |
| Does not start at login | Check login-item approval on Mac or enable startup again from Windows tray after moving the executable. |
| macOS or Windows blocks app | Use only a trusted release; do not disable OS protection. Signing/notarisation are pending. |

Mac diagnostic commands:

```bash
pgrep -fl SAMWidgetStudio
defaults read "$HOME/Applications/Widget.app/Contents/Info" CFBundleShortVersionString
media-control get --no-artwork
```

Use Widget → Troubleshooting → System Health on Mac or the tray's System Health on Windows for additional information.

## Uninstall

Disable Launch at Login from the menu bar/tray, then quit Widget. On macOS, move `~/Applications/Widget.app` to Trash. On Windows, remove the complete extracted application folder. Keep local data if you want to reinstall with the same settings. For a full reset, back up and remove the appropriate data directory listed above, and review the macOS preference domain if necessary. Do not remove unrelated music-player data, system caches or other utilities. If Windows startup remains after deleting the app, remove only its own registry value:

```powershell
Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name Widget -ErrorAction SilentlyContinue
```

Homebrew `media-control` and ShairportQt are independent dependencies; uninstall them separately only if no longer needed by other apps.

## Testing and release status

| Verification | Status for RC2 |
| --- | --- |
| Portable Swift regression assertions | 25/25 passed (maintainer's local run) |
| macOS CI build | Successful (reported GitHub Actions result) |
| Windows CI build and test workflow | Successful (reported GitHub Actions result; 37 assertions defined in the source) |
| Four ZIP packages | Downloaded and integrity-checked by maintainer |
| Apple Silicon macOS installation | Passed |
| macOS functional testing | 15/15 maintainer-reported checks passed |
| Intel macOS live runtime | Pending |
| Windows x64 / ARM64 live runtime | Pending |
| Production signing and notarisation | Pending |
| Whole-project licensing review | Pending |

The macOS checklist covered desktop layouts, lock screen, Apple Music, Spotify, JioSaavn browser, YouTube Music, automatic source switching, AirPlay, artwork/timeline, online and word-level lyrics, sleep/wake, restart persistence, launch at login and coexistence with SlideSense. These results apply to the maintainer's tested machine, not every possible configuration. No equivalent Windows live test results have been supplied. Earlier test reports document the preparation environment; the table above distinguishes later maintainer-reported results from those initial checks.

Known limitations: intermittent Apple Music lyric cache misses, no universal word timing for all tracks, source/command availability varies by player, no native Windows AirPlay receiver or secure lock screen overlay, no full Windows widget parity, unsigned/not notarised distribution and unverified long-duration battery/CPU usage for RC2. Earlier v3.2 short-run CPU/memory measurements do not establish v4.0 performance.

## Roadmap

| Milestone | Status |
| --- | --- |
| v3.1.1 macOS stable | Released |
| v3.2 performance and reliability | Tested release candidate |
| v4.0 Alpha 1 universal media | Incorporated into RC2 |
| v4.0 Alpha 2 Windows native | Incorporated into RC2 |
| v4.0 Alpha 3 universal lyrics | Incorporated into RC2 |
| v4.0 Alpha 4 appearance and customisation | Incorporated into RC2 |
| v4.0 RC1 | Superseded |
| v4.0 RC2 AirPlay companion and word-level lyrics | Published pre-release |
| v4.0 stable | Pending remaining native tests and distribution review |

Future targets include Windows widget parity, improved multi-monitor layout handling, more robust media and lyrics compatibility, signed distribution and production-ready installation/upgrade experiences.

## Contributing and support

Report reproducible issues via [GitHub Issues](https://github.com/Sam30-beep/Widget/issues). Include your Widget version, OS version, architecture, active music source, steps to reproduce, expected/actual behaviour and redacted logs or screenshots. For Windows AirPlay, include receiver name/version and whether its system media session appears. Avoid sending private caches, passwords or complete commercial lyrics.

Create a development branch for changes, keep stable release tags intact, run relevant portable tests and CI, and test the affected platform natively. Do not label unverified changes as stable. Public visibility alone does not grant an open-source license; review contribution and redistribution rights before distributing modified code.

## License and acknowledgements

Widget is maintained by [Sam30-beep](https://github.com/Sam30-beep). A whole-project license has not been selected in the RC2 source. Do not assume the entire repository is MIT-licensed because third-party MIT notices are included. Preserve copyright/license notices and review all distribution obligations. This README does not grant any new license.

- [SkyLightWindow](https://github.com/Lakr233/SkyLightWindow) — inspiration/adapted private-window integration; MIT notice in `SkyLightWindow-LICENSE.txt`.
- [Apple Music Lyrics](https://github.com/Takpap/apple-music-lyrics) — local lyric cache reader/parser; included MIT notice in `AppleMusicLyrics/LICENSE.txt`.
- [media-control](https://github.com/ungive/media-control) — optional macOS system media CLI; separate upstream project.
- [LRCLIB](https://lrclib.net/) — optional timed-lyrics provider.
- [Open-Meteo](https://open-meteo.com/) — macOS weather lookup.
- [ShairportQt](https://github.com/Frank-Friemel/ShairportQt) — optional Windows receiver; separate GPL-3.0 project.
- [Microsoft GSMTC](https://learn.microsoft.com/en-us/uwp/api/windows.media.control.globalsystemmediatransportcontrolssessionmanager) — Windows media-session API.

Widget is an independent project and is not affiliated with or endorsed by Apple, Microsoft, Spotify, JioSaavn, Google or other music services. All third-party names and trademarks belong to their respective owners.

---

<div align="center">

**Widget — Your desktop. Your way.**

[Repository](https://github.com/Sam30-beep/Widget) · [Releases](https://github.com/Sam30-beep/Widget/releases) · [Issues](https://github.com/Sam30-beep/Widget/issues)

</div>
