#!/bin/bash
# Builds the Atomic document editor's page (the web renderer of
# atomic-server, next to this repository) and puts it into assets/embed,
# where the app ships it. Run before `flutter run` on a device, and again
# after a change in atomic-server's browser/.
#
#   ./scripts/build_embed.sh
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
atomic="${ATOMIC_SERVER:-$here/../atomic-server}"
"$atomic/flutter/scripts/build_embed.sh"
dest="$here/assets/embed"
find "$dest" -type f ! -name '.gitkeep' -delete
cp -R "$atomic/flutter/assets/embed/." "$dest/"
echo "embed: $(du -sh "$dest" | cut -f1) in $dest"
