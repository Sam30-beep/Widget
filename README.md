# Widget 3.1.1 — Stable

This source upgrade retains the installed app name, bundle ID, desktop/lock skin paths and preferences. From this folder, run `bash upgrade.sh` on macOS with the macOS 26 SDK installed. It backs up the existing app and skin files before building. Existing skin files are not overwritten. Keep previous source folders as recovery copies.

## Everyday use
Right-click any desktop widget: Edit Widget, Size (Small/Medium/Large/Custom), Lock/Unlock Position, Remove. In custom resize mode, use the corner handle; Done saves and Cancel restores. The non-modal inspector previews font, size, width/height, colour, opacity, horizontal and vertical text alignment, and screen placement presets. Clock/date format is editable. Position locks prevent geometry changes. The full menu-bar editor still contains advanced styling and widget creation/import/export.

Music: the widget retains the previous track and controls after Music quits. Click play/pause or skip to request playback; Music may launch without activation, and queue restoration is controlled by Music. Drag the progress handle to scrub; the seek command runs on release. Drag elsewhere to move an unlocked widget. Lyrics use the local Apple Music cache or imported LRC files. The last rendered lyric is stored locally across app quit and restart. If Music is unavailable, the last lyric stays visible. Cache availability and playback automation depend on macOS permissions and the current song.

Launch at login is registered once when possible, using Apple's SMAppService; the Settings > Launch at Login menu-bar option can be used to change it. Layouts, enabled/hidden states and position locks are saved locally. macOS controls login-item and Automation approvals; re-signing an app during an upgrade may require renewed approval.

Lock-screen widgets are display-only. To edit them use Widget > Edit Lock Screen… / Done Editing Lock Screen. The bottom-centre authentication region is reserved. Bottom centre placement snaps above that region. Keep native authentication and system wallpaper settings unchanged. The SkyLight integration uses private APIs and may break with OS updates. Music timing is estimated from the last sample if locked-session queries fail; actual seek controls are available only on unlocked desktop widgets.

## V3 changes
The menu bar has seven top-level actions: Edit Widgets, Edit Lock Screen, Show Desktop Widgets, Show Lock Screen Widgets, Settings, Troubleshooting, Quit. Settings contains login, preview and redundant music controls. Troubleshooting contains live status, manual refresh, layout recovery and logs.

Skin files are validated and written atomically, with last-good copies. Invalid primary files are left intact until an explicit save/recovery, and are archived before replacement. A process lock prevents duplicate instances. Sleep/wake notifications suspend/resume work and visible widgets are preferentially redrawn. Polling slows while playback is idle. The upgrade backs up the previous app, configuration and preferences where export is available; it attempts application rollback if the replacement fails the startup process check. The check does not validate actual widget rendering. No persistent crash-restart daemon is installed; manual restart and launch at login remain available. Consistent existing bundle identity is retained but ad-hoc signing cannot guarantee permissions across upgrades.

## Verification
Swift source was syntax-parsed, shell scripts syntax-checked, geometry and persistence model tested outside macOS. AppKit compilation and actual window, Apple Music and login-item behaviour must be verified on your Mac. No Full Disk Access, sudo, or security-setting changes are requested by the installer.

SkyLightWindow and the Apple Music lyric-cache reader/parser retain their respective MIT license notices in this source package.

## 3.1: AirPlay receiver support (experimental)
Install Homebrew's `media-control` separately. The app looks for it in the standard Apple Silicon or Intel Homebrew locations. System Now Playing samples matching the Control Centre music receiver take priority over Music.app. Metadata is sampled roughly every second during playback and every two seconds when idle. Artwork is fetched separately, and transport commands are checked against the enabled capabilities of a fresh session sample. The CLI targets the current system session; source changes during command execution are still possible. Music.app remains the fallback when no receiver session is reported. Lyrics use the existing Mac-local cache and LRC support; the app cannot read uncached lyrics from the iPhone. No changes to existing layouts or login item identity. Actual AirPlay controls, artwork and lock screen behaviour require macOS testing.

### 3.1.1 source switching and lyrics

A paused Control Centre receiver is now checked against local Music playback before it is selected. Playing local Music wins over a paused receiver, and if both are paused the previously selected valid source is retained. Active remote playback retains priority. Local commands remain local when a paused receiver is left behind; commands on a changed remote track are rejected until the widget refreshes. Lyrics lookups follow the selected track, keep a bounded memory cache of successfully matched documents, and show a specific cache-miss status for AirPlay. AirPlay does not transmit the full timed lyrics; uncached tracks still require lyrics to be loaded on the Mac. Native compilation and actual source transitions need verification on macOS.
