#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -s) == Darwin ]] || { echo 'Requires macOS'; exit 1; }
backup="$HOME/SAM-Widget-Backups/v40-alpha1-$(date +%Y%m%d-%H%M%S)-$$"
mkdir -p "$backup"
app="$HOME/Applications/Widget.app"
legacy="$HOME/Applications/SAM Widget Studio V2.app"
if [[ -e "$app" && -e "$legacy" ]]; then
    echo 'Both app bundles exist; no changes made.'; exit 1
fi
[[ ! -e "$legacy" ]] || app="$legacy"
config="$HOME/Library/Application Support/SAM Widget Studio V2"
[[ ! -d "$app" ]] || ditto "$app" "$backup/$(basename "$app")"
[[ ! -d "$config" ]] || ditto "$config" "$backup/config"
if /usr/bin/defaults export local.sam.widgetstudio.v2 "$backup/preferences.plist" >/dev/null 2>&1; then :; else echo "Preferences export not available; existing domain is not modified."; fi
echo "Recovery backup: $backup"
bash install.sh
