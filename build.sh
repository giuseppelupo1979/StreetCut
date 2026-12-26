#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=StreetCut.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -O -parse-as-library -module-cache-path "${TMPDIR:-/tmp}/scmodules" -target arm64-apple-macos14.0 Sources/StreetCut/*.swift -o "$app/MacOS/StreetCut"
cp -R Esempio "$app/Resources/"
cp Info.plist "$app/"
cp LICENSE LICENSES.md "$app/Resources/"
if test -f StreetCut.icns; then cp StreetCut.icns "$app/Resources/"; fi
codesign --force --sign - StreetCut.app
