#!/bin/zsh
# From any folder: tools/render_track_joins.sh /path/to/new-output
set -eu
cd "${0:A:h:h}"
out=${1:?Pass a destination directory}
H='Hot Wheels v Human/Core'
mkdir -p "$out"
swiftc -O -parse-as-library -suppress-warnings \
  "$H"/TrackKit/{PieceCatalog,PieceType,WideLoop,TrackLayoutSolver,BlueprintValidator}.swift \
  "$H"/RaceCore/RaceTuning.swift "$H"/Models/{CarDesign,DriverProfile,MatchConfig,TrackBlueprint}.swift \
  tools/render_track_joins.swift -o "$out/render"
"$out/render" "$out"
swift tools/track_join_book.swift "$out"
