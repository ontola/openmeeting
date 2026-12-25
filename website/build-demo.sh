#!/bin/bash
# Bouwt twee webversies van de app voor op de website. Netlify draait dit bij
# elke deploy; lokaal kan het ook, met Flutter en pnpm op het PATH of zonder
# (dan haalt het script ze zelf op).
#
#   website/demo/  de voorbeeldgemeente in het geheugen, zonder server of account
#   website/app/   de app zelf, waarin je inlogt (OM_WEB)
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

# Alleen packages/ en browser/ van atomic-server, de rest is niet nodig.
atomic="$work/atomic-server"
rm -rf "$atomic"
git clone -q --depth 1 --branch "$atomic_ref" --filter=blob:none --sparse \
  https://github.com/ontola/atomic-server.git "$atomic"
git -C "$atomic" sparse-checkout set packages browser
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
# Van de webversie met inloggen, als die hier al eens gebouwd is.
rm -rf "$site/demo/atomic"
echo "demo: $(du -sh "$site/demo" | cut -f1) in $site/demo"

if ! command -v pnpm >/dev/null; then
  pnpm_version="$(sed -n 's/.*"packageManager": "pnpm@\([0-9.]*\).*/\1/p' "$atomic/browser/package.json")"
  npm install --silent --no-save --prefix "$work/pnpm" "pnpm@$pnpm_version"
  export PATH="$work/pnpm/node_modules/.bin:$PATH"
fi
ATOMIC_SERVER="$atomic" "$app/scripts/build_web_bridge.sh"
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --base-href /app/ \
  --dart-define=OM_WEB=true
rm -rf "$site/app"
cp -R build/web "$site/app"
sed -i.bak -e 's/OpenMeeting demo/OpenMeeting/' \
  -e 's/content="Demo van OpenMeeting[^"]*"/content="Inloggen bij OpenMeeting, de raadsinformatie-app."/' \
  "$site/app/index.html"
rm "$site/app/index.html.bak"
echo "app: $(du -sh "$site/app" | cut -f1) in $site/app"
