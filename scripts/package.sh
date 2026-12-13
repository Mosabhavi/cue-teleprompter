#!/bin/bash
# Wraps build/Cue.app into build/Cue.dmg (drag-to-Applications) and build/Cue.zip.
set -euo pipefail
cd "$(dirname "$0")/.."

rm -rf build/dmg build/Cue.dmg build/Cue.zip
mkdir -p build/dmg
cp -R build/Cue.app build/dmg/
ln -s /Applications build/dmg/Applications
hdiutil create -volname "Cue" -srcfolder build/dmg -ov -format UDZO build/Cue.dmg
ditto -c -k --keepParent build/Cue.app build/Cue.zip
rm -rf build/dmg
ls -lh build/Cue.dmg build/Cue.zip
