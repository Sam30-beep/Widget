# Release gate

Do not promote to `v4.0.0` stable until these checks are complete.

- [ ] GitHub Actions macOS arm64 and x86_64 builds pass for the candidate commit.
- [ ] GitHub Actions Windows x64 and arm64 builds pass; all 22 C# and 25 Swift portable assertions pass.
- [ ] Native clean install/upgrade, restart, settings recovery, login, suspend/resume and no duplicate instances.
- [ ] Native Apple Music and Spotify tests on both OSes; JioSaavn/YouTube Music browser media sessions; track/source change, unsupported controls, unknown duration behavior, no accidental app launch.
- [ ] macOS AirPlay and read-only lock screen, native authentication unobstructed.
- [ ] Windows drag, resizing, position lock, appearance persistence, tray and startup; verify no secure lock screen modifications.
- [ ] Artwork and cached metadata restored, no stale cross-track artwork.
- [ ] Imported LRC offset and seek; online lyrics disabled by default, correct opt-in prompt, no stale lyrics after source changes, unavailable/offline handling.
- [ ] Observe long-duration idle/playback CPU, memory and battery on both platforms.
- [ ] Source/privacy audit; confirm project license and third-party notices; no personal data, cached lyrics or tokens.
- [ ] Sign/notarize distributable macOS package and sign Windows packages as applicable; document actual minimum supported OS builds.

Keep v3.1.1 stable release/tag intact. Publish this candidate as a prerelease; do not merge into main until reviewed and approved. `main` already includes Alpha 1 according to the repository audit, so tags, not main HEAD, identify the old stable release.

RC2: validate companion AirPlay audio/session disconnect and native word highlighting on Windows before stable promotion.
