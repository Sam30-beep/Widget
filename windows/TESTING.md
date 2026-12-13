# Alpha 2 verification checklist

Status at handoff: source package checked for archive integrity, XML, YAML and import behavior; no .NET SDK or native Windows runtime available in authoring environment. The 11 C# arithmetic checks and native build have not yet run. Capture actual results before marking PASS.

| Test | Acceptance criteria |
| --- | --- |
| CI x64 / ARM64 | Both publishes finish; timeline checks pass; artifacts downloadable. |
| Launch | Tray and both windows visible; second instance exits. |
| Spotify desktop | Metadata, artwork, state, enabled controls and progress match player. |
| Apple Music Windows | Same checks; no unintended launch when closed. |
| JioSaavn browser | Windows Now Playing exposes session; widget follows metadata and supported controls. |
| YouTube Music browser | Same checks; browser ID is acceptable. |
| Other media | VLC/Amazon Music etc. only if GSMTC session is exposed. |
| Switching | Paused old source loses to playing current source; no wrong-source controls when switching quickly. |
| Same app sessions | Two browser sessions; verify controls never target stale track; rejected command acceptable. |
| Explicit transport | Play when paused, pause when playing; no unintended toggle on stale samples. |
| Seeking | One seek per drag; disabled for unknown duration or unsupported seek. Test keyboard, mouse, touch if available. |
| Lyrics | Import legally obtained LRC; changes follow elapsed time and track; no previous-track lines on new track. |
| Cached state | Quit player and restart Widget; cached info/artwork restored, timeline frozen, commands disabled until session returns. |
| Persistence | Drag, resize, position lock, toggle visibility, quit and restart. |
| Startup | Toggle launch at login only from permanent publish folder; sign out/in; toggle off and verify. |
| Sleep/wake | Suspend and resume; confirm new playback sample. |
| Performance | Record idle/playing CPU and working set for 60 seconds, including helpers if any. |
| Failure cases | Missing artwork, no player, unsupported controls, changing tracks during artwork retrieval, disconnect, corrupt settings. |
| macOS regression | Confirm branch diff touches no existing Mac files; do not reinstall macOS for this Windows-only change. |

Do not report unsupported players as passing. Record Windows version, architecture, app/browser version and the exact failed action. For diagnostics, use tray > System Health and Windows Now Playing. Keep screenshots free of personal data.

## RC2 manual gates

- Install a trusted ShairportQt build separately, enable SMTC, password-protect receiver, connect iPhone on private LAN. Verify audio, metadata, artwork, controls, and timeline where exposed.
- Disconnect and play Spotify; verify no stale receiver controls and correct source switching.
- Import synthetic enhanced LRC and TTML fixtures, check word boundaries, silence gaps, seeking, pause, restart, malformed-file rejection and ordinary LRC fallback.
- Confirm no online lyrics traffic when disabled. Test both x64 and ARM64 where available.
