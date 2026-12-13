#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
swiftc -swift-version 5 UniversalLyrics.swift AirPlay.swift AppleMusicLyrics/Models.swift tests/PortableTests.swift -o "$work/widget-tests"
"$work/widget-tests"
swiftc -frontend -parse main.swift SkinStore.swift AirPlay.swift UniversalLyrics.swift AppleMusicLyrics/*.swift
bash -n install.sh upgrade.sh
