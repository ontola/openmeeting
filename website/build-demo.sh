#!/bin/bash
# Bouwt de web-demo van de app (de voorbeeldgemeente in het geheugen, zonder
# server of account) en zet hem in website/demo/. Netlify draait dit bij elke
# deploy; lokaal kan het ook, met Flutter op het PATH of zonder (dan haalt het
# script Flutter zelf op).
#
#   bash website/build-demo.sh
set -euo pipefail
site="$(cd "$(dirname "$0")" && pwd)"
app="$(cd "$site/.." && pwd)"
flutter_version="${FLUTTER_VERSION:-3.44.7}"
# Dezelfde atomic-server-versie als de store-workflows.
atomic_ref="${ATOMIC_SERVER_REF:-develop}"
work="${DEMO_WORK_DIR:-$app/.demo-build}"
mkdir -p "$work"

if ! command -v flutter >/dev/null; then
  if [ ! -x "$work/flutter/bin/flutter" ]; then
    curl -sSfL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${flutter_version}-stable.tar.xz" \
      | tar -xJ -C "$work"
  fi
  export PATH="$work/flutter/bin:$PATH"
  git config --global --add safe.directory "$work/flutter"
fi
flutter config --no-analytics >/dev/null
flutter --version

# Alleen packages/ van atomic-server, de rest is niet nodig voor de web-build.
atomic="$work/atomic-server"
rm -rf "$atomic"
git clone -q --depth 1 --branch "$atomic_ref" --filter=blob:none --sparse \
  https://github.com/ontola/atomic-server.git "$atomic"
git -C "$atomic" sparse-checkout set packages
echo "atomic-server $atomic_ref $(git -C "$atomic" rev-parse --short HEAD)"

cd "$app"
overrides="$app/pubspec_overrides.yaml"
if [ -e "$overrides" ] && [ -z "${NETLIFY:-}" ]; then
  echo "pubspec_overrides.yaml bestaat al, die gebruik ik zoals hij is."
else
  cat > "$overrides" <<YAML
dependency_overrides:
  atomic_sync:
    path: $atomic/packages/atomic_sync
  atomic_sync_flutter:
    path: $atomic/packages/atomic_sync_flutter
  atomic_sync_web:
    path: $atomic/packages/atomic_sync_web
  atomic_sync_ui:
    path: $atomic/packages/atomic_sync_ui
  atomic_embed:
    path: $atomic/packages/atomic_embed
YAML
fi

# Geen CDN: CanvasKit en lettertypen komen van onze eigen site, niet van Google.
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href /demo/
rm -rf "$site/demo"
cp -R build/web "$site/demo"
echo "demo: $(du -sh "$site/demo" | cut -f1) in $site/demo"
