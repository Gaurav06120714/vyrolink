#!/usr/bin/env bash
# Builds the web chat (ADR-040) into app/build/web, ready to host as a static site.
# Usage: [VL_SCRIPTS=https://site/chat/] tools/build-web.sh https://your-mailbox.onrender.com [extra flutter args]
# VL_SCRIPTS is where the chat is served; scripts from anywhere else are refused
# (default 'self', for local testing).
# Everything is served from the site itself (no CDN); the page's
# Content-Security-Policy allows connections only to that mailbox.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MAILBOX="${1:?usage: tools/build-web.sh <mailbox URL>}"; shift
"$ROOT/tools/build-core-web.sh"
cd "$ROOT/app"
flutter build web --release --no-web-resources-cdn --dart-define=VL_MAILBOX="$MAILBOX" "$@"
# This is a dart2js + CanvasKit build: the skwasm, wimp and webparagraph
# renderers and debug symbols are never loaded, so do not ship them (~17 MB).
rm -rf build/web/canvaskit/skwasm* build/web/canvaskit/wimp.* build/web/canvaskit/webparagraph \
  build/web/.last_build_id build/web/canvaskit/*.symbols build/web/canvaskit/chromium/*.symbols
# Only the web chat's own scripts may run (ADR-040): limited to the chat's
# folder, which also keeps out anything a host injects elsewhere on the site.
# Connections: the mailbox, and fonts Flutter fetches for characters it lacks.
CSP="<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'self'; script-src ${VL_SCRIPTS:-'self'} 'wasm-unsafe-eval'; connect-src 'self' $MAILBOX https://fonts.gstatic.com; font-src 'self' https://fonts.gstatic.com; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; media-src 'self' blob: mediastream:; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'none'\">"
python3 - "$CSP" build/web/index.html <<'PY'
import re, sys
csp, path = sys.argv[1], sys.argv[2]
s = open(path).read()
s, n = re.subn(r"<!-- __VL_CSP__.*?-->", lambda _: csp, s, count=1, flags=re.S)
assert n == 1, "CSP placeholder not found in index.html"
open(path, "w").write(s)
PY
echo "Built app/build/web for mailbox $MAILBOX"
