#!/bin/bash
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
swiftc -O -module-cache-path "${TMPDIR:-/tmp}/scmodules" -target arm64-apple-macos14.0 Sources/StreetCut/Style.swift Sources/StreetCut/Media.swift Sources/StreetCut/Sync.swift Sources/StreetCut/Export.swift Sources/StreetCut/MP4.swift Sources/StreetCut/MP4Options.swift Sources/StreetCut/Parts.swift Sources/StreetCut/Effect.swift Sources/StreetCut/Check.swift Sources/StreetCut/TimingInput.swift Tests/Smoke.swift -o "$dir/test"
bundle=$("$dir/test" "$dir")
echo "$bundle"
dtd="/Applications/Final Cut Pro.app/Contents/Frameworks/Interchange.framework/Versions/A/Resources/FCPXMLv1_15.dtd"
if test -f "$dtd"; then
  cp "$dtd" "$dir/schema.dtd"
  find "$dir" -name Info.fcpxml | while read -r project; do
    xmllint --noout --dtdvalid "$dir/schema.dtd" "$project"
  done
  echo "Schema FCPXML 1.15 verificato"
fi
