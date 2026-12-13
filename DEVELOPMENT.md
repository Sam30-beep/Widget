# Widget development — v3.2.0

Base: macOS v3.1.1 Stable. This is a development build, not a stable release.

- Static text and photo widgets no longer redraw every second; editing still explicitly invalidates their views.
- Battery and storage widgets refresh every five seconds rather than every second.
- Scheduled polling and rendering stop while the display is asleep; wake requests a fresh sample.
- Remote playback samples started before a Music event are rejected; queued urgent refreshes are drained, including when falling back to local Music.
- The active playback, lyrics and source-switching intervals are unchanged while the display is awake. Existing artwork, lyrics, authentication region, app identity and configuration paths remain unchanged.

## Verification on macOS

Compare Activity Monitor CPU and Energy Impact with the v3.1.1 baseline under the same conditions (idle desktop, playing Music, playing AirPlay). Do not claim a measured improvement until tested. Test clock/date, static text/photo edits, battery/storage updates, all music and AirPlay controls, cached lyrics, automatic source switching, lock screen, sleep/wake and restart. Test a rapid sequence of track changes and verify current artwork/lyrics. Check launch at login and native authentication. Report failures before promoting or merging.

## Release roadmap

- v3.1.1: preserved stable tag and branch.
- v3.2.0: performance and reliability development; native regression testing pending.
- v4.0 alpha: add the Windows preview separately on develop after macOS testing.
- v4.0 beta: build and test on both platforms.
- v4.0 stable: promote only after both platforms pass applicable tests. Windows secure lock-screen overlays and AirPlay parity are not promised.
