#!/bin/bash
# Generate all macOS app icon and web asset PNGs from voican_icon.svg
# Usage: ./Scripts/generate_icons.sh
# Requires: playwright (npx playwright@1.58.2)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG_PATH="${REPO_ROOT}/voican_icon.svg"
ICON_DIR="${REPO_ROOT}/Voican/Assets.xcassets/AppIcon.appiconset"
WEB_DIR="${REPO_ROOT}/www/public"
TMP_FILES=()

cleanup() {
  if [ ${#TMP_FILES[@]} -gt 0 ]; then
    rm -f "${TMP_FILES[@]}"
  fi
}

trap cleanup EXIT

if [ ! -f "$SVG_PATH" ]; then
  echo "Error: ${SVG_PATH} not found"
  exit 1
fi

if ! command -v npx &>/dev/null; then
  echo "Error: npx not found — install Node.js to continue"
  exit 1
fi

SVG_CONTENT=$(<"$SVG_PATH")

renderable_svg() {
  local WIDTH=$1
  local HEIGHT=$2

  python3 - "$SVG_PATH" "$WIDTH" "$HEIGHT" <<'PY'
import pathlib
import re
import sys

svg_path = pathlib.Path(sys.argv[1])
width = sys.argv[2]
height = sys.argv[3]
svg = svg_path.read_text()

svg = re.sub(r'\swidth="[^"]*"', '', svg, count=1)
svg = re.sub(r'\sheight="[^"]*"', '', svg, count=1)
svg = re.sub(r'<svg\b', f'<svg width="{width}" height="{height}"', svg, count=1)

print(svg, end='')
PY
}

render_icon() {
  local SIZE=$1
  local OUTPUT=$2
  local BG_COLOR=${3:-"#0a0a0f"}

  local TMP_HTML
  TMP_HTML=$(mktemp "/tmp/voican-icon-render-${SIZE}-XXXXXX.html")
  TMP_FILES+=("$TMP_HTML")

  cat > "$TMP_HTML" << ENDHTML
<html>
<body style="margin:0;padding:0;width:${SIZE}px;height:${SIZE}px;overflow:hidden;background:${BG_COLOR}">
${SVG_SIZED}
</body>
</html>
ENDHTML

  npx playwright@1.58.2 screenshot \
    --viewport-size="${SIZE},${SIZE}" \
    --wait-for-timeout=300 \
    "file://${TMP_HTML}" \
    "${OUTPUT}"

  echo "  ✓ ${OUTPUT##*/} (${SIZE}x${SIZE})"
}

render_og() {
  local OUTPUT=$1
  local ICON_SVG
  ICON_SVG=$(renderable_svg "140" "140")

  local TMP_HTML
  TMP_HTML=$(mktemp "/tmp/voican-og-render-XXXXXX.html")
  TMP_FILES+=("$TMP_HTML")

  cat > "$TMP_HTML" << ENDHTML
<html>
<body style="background:#0a0a0f;display:flex;align-items:center;padding:80px 100px;height:100vh;margin:0;box-sizing:border-box;font-family:system-ui,-apple-system,sans-serif;color:#f5f5f7;position:relative;overflow:hidden">
<div style="position:absolute;top:0;bottom:0;left:10%;width:1px;border-left:1px dashed #1e1e28"></div>
<div style="position:absolute;top:0;bottom:0;left:30%;width:1px;border-left:1px dashed #1e1e28"></div>
<div style="position:absolute;top:0;bottom:0;left:50%;width:1px;border-left:1px dashed #1e1e28"></div>
<div style="position:absolute;top:0;bottom:0;left:70%;width:1px;border-left:1px dashed #1e1e28"></div>
<div style="position:absolute;top:0;bottom:0;left:90%;width:1px;border-left:1px dashed #1e1e28"></div>
<div style="position:relative;z-index:1;display:flex;gap:60px;align-items:center">
<div style="flex-shrink:0">${ICON_SVG}</div>
<div>
<h1 style="font-size:64px;font-weight:700;line-height:1;letter-spacing:-0.02em;margin:0;max-width:700px">Dictation that never leaves your <span style="color:#eab308">Mac</span></h1>
<p style="font-size:22px;color:#8b8b9e;margin-top:20px;max-width:550px;line-height:1.5">Open-source voice-to-text powered by Cohere Transcribe and Whisper. Runs entirely on your Apple Silicon Mac.</p>
<div style="display:flex;gap:12px;margin-top:32px">
<span style="border:1px solid #2a2a35;padding:8px 16px;font-size:13px;color:#8b8b9e;font-family:monospace">Local Only</span>
<span style="border:1px solid #2a2a35;padding:8px 16px;font-size:13px;color:#8b8b9e;font-family:monospace">Open Source</span>
<span style="border:1px solid #2a2a35;padding:8px 16px;font-size:13px;color:#8b8b9e;font-family:monospace">Apple Silicon</span>
</div></div></div>
<div style="position:absolute;bottom:-100px;right:-100px;width:400px;height:400px;background:radial-gradient(circle,rgba(234,179,8,0.08),transparent 70%)"></div>
</body></html>
ENDHTML

  npx playwright@1.58.2 screenshot \
    --viewport-size="1200,630" \
    --wait-for-timeout=500 \
    "file://${TMP_HTML}" \
    "${OUTPUT}"

  echo "  ✓ ${OUTPUT##*/} (1200x630)"
}

# pre-compute the sized svg once — reused by every render_icon call
SVG_SIZED=$(renderable_svg "100%" "100%")

# ── macOS App Icon ──
echo "Generating macOS app icons..."
mkdir -p "$ICON_DIR"

render_icon 16   "${ICON_DIR}/icon_16x16.png"
render_icon 32   "${ICON_DIR}/icon_16x16@2x.png"
render_icon 32   "${ICON_DIR}/icon_32x32.png"
render_icon 64   "${ICON_DIR}/icon_32x32@2x.png"
render_icon 128  "${ICON_DIR}/icon_128x128.png"
render_icon 256  "${ICON_DIR}/icon_128x128@2x.png"
render_icon 256  "${ICON_DIR}/icon_256x256.png"
render_icon 512  "${ICON_DIR}/icon_256x256@2x.png"
render_icon 512  "${ICON_DIR}/icon_512x512.png"
render_icon 1024 "${ICON_DIR}/icon_512x512@2x.png"

# ── Web Assets ──
echo ""
echo "Generating web assets..."
mkdir -p "$WEB_DIR"

render_icon 32   "${WEB_DIR}/favicon-32x32.png"
render_icon 180  "${WEB_DIR}/apple-touch-icon.png"
render_icon 192  "${WEB_DIR}/icon-192.png"
render_icon 512  "${WEB_DIR}/icon-512.png"
cp "$SVG_PATH" "${WEB_DIR}/favicon.svg"
echo "  ✓ favicon.svg (copied)"

# ── OG Image ──
echo ""
echo "Generating OG image..."
render_og "${WEB_DIR}/og-image.png"

ICON_PNGS=( "${ICON_DIR}"/*.png )
WEB_PNGS=( "${WEB_DIR}"/*.png )
echo ""
echo "Done! Generated ${#ICON_PNGS[@]} macOS icons + ${#WEB_PNGS[@]} web assets."
