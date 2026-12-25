#!/bin/bash
# Builds Atomic's library for the browser (atomic-server, next to this
# repository) and puts it into web/atomic, where the signed-in web app loads
# it. Run before a web build with OM_WEB, and again after a change in
# atomic-server's browser/.
#
#   ./scripts/build_web_bridge.sh
#   flutter build web --no-web-resources-cdn --dart-define=OM_WEB=true
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
browser="${ATOMIC_SERVER:-$here/../atomic-server}/browser"
# From that folder: Corepack picks the pnpm version by where it is started.
(
  cd "$browser"
  pnpm --filter '@tomic/flutter-web...' install --frozen-lockfile
  pnpm --filter '@tomic/flutter-web...' run build
)
mkdir -p "$here/web/atomic"
cp "$browser"/flutter-web/dist/* "$here/web/atomic/"
echo "web/atomic: $(du -sh "$here/web/atomic" | cut -f1)"
