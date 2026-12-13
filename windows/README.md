# Widget 4.0.0-alpha.2 — Windows

Native Windows development edition of Widget. This is an additive port of the previous Windows preview, not a replacement for the macOS app. The macOS Alpha 1 files remain at the repository root. Windows uses C#, WPF, .NET 10 and the Windows Global System Media Transport Controls (GSMTC) session manager. It does not depend on AppleScript, SkyLight, Homebrew or a music service login.

## Features in this source

- Independent espresso-themed clock/date and music windows with artwork, track metadata, source app ID and progress.
- Session selection: actively playing current Windows session first, otherwise an actively playing previously selected session or another playing session, otherwise current or retained paused session. No player is launched by Widget. Browser sessions may identify the browser rather than the streaming service.
- Explicit Play/Pause, Previous/Next and Seek when the selected session advertises support. Recheck source and track immediately before dispatch; reject a stale command. If WinRT returns multiple sessions from one app, do not use app ID alone to identify the session. A race after checking remains possible. Commands during an outstanding refresh can be ignored; retry after the widget updates.
- System session-change events, 1-second playing / 2-second paused polling fallback, timeline interpolation at reported playback rate, suspended polling/rendering during system sleep, refresh after resume.
- Last track, bounded artwork cache (20 files, max 8 MiB each), and local track-matched imported LRC lyrics. A closed player leaves a cached display with controls disabled. No network lyrics provider or uncached iPhone lyrics.
- Drag using heading, resize using grip, lock positions, hide/show, always-on-top option, reset position, tray icon, System Health and manual refresh. Optional launch at login via the current user's Run registry key; no admin required. The executable must remain at its registered path.
- Local settings and cache under `%LOCALAPPDATA%\Widget`. No automatic upload or telemetry in this source. Keep that data out of Git.

## Requirements

Windows 11 recommended; project targets Windows SDK 10.0.19041.0, not a claim of runtime compatibility with all Windows 10 releases. .NET 10 SDK to build; published self-contained folders include the runtime. Git is optional for local build. Compatible player must expose a system media session. Test Spotify and Apple Music for Windows, JioSaavn and YouTube Music in a compatible browser, and other players individually. Some players omit artwork, duration or transport commands. An unknown-duration stream can display metadata, but seeking is disabled. No secure lock-screen overlay or built-in AirPlay receiver.

## Build and run (PowerShell from repository root)

```powershell
winget install --id Microsoft.DotNet.SDK.10 -e
# Restart terminal if dotnet is not on PATH.
dotnet --info
dotnet run --project .\windows\tests\MediaMath.Tests.csproj -c Release
dotnet build .\windows\Widget.Windows\Widget.Windows.csproj -c Debug
dotnet run --project .\windows\Widget.Windows\Widget.Windows.csproj
```

For a portable self-contained build (exit any running debug instance first):

```powershell
dotnet publish .\windows\Widget.Windows\Widget.Windows.csproj -c Release -r win-x64 --self-contained true -o .\windows\publish\win-x64
.\windows\publish\win-x64\Widget.exe
```

For Windows on ARM, replace `win-x64` with `win-arm64`. Keep the whole publish folder together. No signed installer/MSIX yet. If enabling launch at login, first put the folder in a permanent location and disable the option before moving/deleting it. To remove startup registration if the app has been deleted, run `Remove-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name Widget -ErrorAction SilentlyContinue`.

## GitHub CI

`.github/workflows/windows.yml` runs timeline checks and publishes x64/ARM64 artifacts on Windows runners when these files change, and supports manual dispatch. Check the Actions run; success proves compilation and arithmetic checks, not UI/media functionality. An ARM64 publish on x64 does not prove ARM64 runtime behavior. See `TESTING.md` for native acceptance checks. Do not merge into the stable release branch or promote this alpha until verified.

## Known gaps

Full theme/font/alignment editor, additional widgets, snapping, multi-monitor placement, desktop-shell anchoring, secure lock screen, AirPlay receiver, online lyrics, word-level lyrics, source icons and a signed installer remain future work. Windows windows currently float independently rather than being part of Explorer's desktop surface. The artwork cache uses metadata-based keys, so indistinguishable releases may share artwork. Cached state is not proof of live playback. No source licence decision is made in this package; preserve existing third-party notices and review before public distribution.

## API references

- https://learn.microsoft.com/en-us/uwp/api/windows.media.control.globalsystemmediatransportcontrolssessionmanager
- https://learn.microsoft.com/en-us/uwp/api/windows.media.control.globalsystemmediatransportcontrolssession
- https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/desktop-to-uwp-enhance

## RC2: AirPlay and word lyrics

See the root README for optional ShairportQt setup and enhanced LRC / absolute-clock TTML imports. AirPlay is companion-based, not built into Widget. Native Windows testing remains pending.
