# Widget 4.0 Alpha 1 — universal macOS media

This experimental branch extends v3.2.0. It does not change app identity, configuration paths, the widget editor or the lock-screen mechanism. `AirPlay.swift` keeps its existing filename for installer compatibility.

- Reads the current system media session for compatible timed tracks from Spotify, browsers and other apps via media-control. Apple Music.app still uses the established native backend; AirPlay remains supported.
- Source/process identity is included in artwork and command matching. System Health displays the detected source name (or bundle ID). Browser sessions show the browser, not necessarily the website.
- Enabled transport commands only; fresh session checks immediately before dispatch. The system CLI still targets the current session, so a race during dispatch cannot be completely eliminated.
- Cached third-party displays do not launch Music.app when the original source disappears. Reopen the original player manually if the session is gone.
- Existing local lyrics/LRC support is retained; no Spotify/JioSaavn lyrics API is added. Unknown-duration or incomplete streams are not supported in Alpha 1. General browser media may include nonmusic content.
- No new services, credentials, account logins or network integrations. Requires the existing Homebrew media-control utility for non-Music sources. Native Windows edition is a separate next phase.

## Test on macOS

1. Spotify: play/pause, next, previous, seek, artwork and title. Test a paused session with Apple Music actively playing.
2. JioSaavn and YouTube Music in a browser: confirm the macOS Control Centre shows the track, then check metadata and supported controls. A browser's capabilities may be limited.
3. Switch between Spotify, browser and Apple Music. Verify no accidental Music.app launch or unintended playback when closing the third-party player. A click during a source transition may be rejected; refresh and retry.
4. Recheck AirPlay and cached lyrics; verify lock-screen updates, sleep/wake, restart, login item and settings.
5. Compare CPU and memory against v3.2 with identical tracks and layouts. Do not mark an integration supported until tested on the target device.

## Limitations
The current system session is used, not a list of every running player. Preferred-player settings, source badges/icons, persistent multi-track lyrics, online lyrics providers and Windows are not implemented in this alpha. The system helper is based on undocumented macOS APIs. Stable source and tags should remain untouched.
