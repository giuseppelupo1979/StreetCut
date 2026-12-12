#!/bin/bash
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
swiftc -module-cache-path "${TMPDIR:-/tmp}/scmodules" Sources/StreetCut/Style.swift Sources/StreetCut/Media.swift Sources/StreetCut/Export.swift Sources/StreetCut/MP4.swift Sources/StreetCut/MP4Options.swift Sources/StreetCut/TimingInput.swift Tests/Smoke.swift -o "$dir/test"
bundle=$("$dir/test" "$dir")
echo "$bundle"
dtd="/Applications/Final Cut Pro.app/Contents/Frameworks/Interchange.framework/Versions/A/Resources/FCPXMLv1_15.dtd"
if test -f "$dtd"; then
  cp "$dtd" "$dir/schema.dtd"
  xmllint --noout --dtdvalid "$dir/schema.dtd" "$bundle/Info.fcpxml"
  echo "Schema FCPXML 1.15 verificato"
fi
