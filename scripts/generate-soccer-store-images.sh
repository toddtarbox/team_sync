#!/usr/bin/env bash
# ==============================================================================
# TeamSync Soccer - Automated App Store & Google Play Image Generator
#
# Usage:
#   ./scripts/generate-soccer-store-images.sh            # Full pipeline (headless capture + framing)
#   ./scripts/generate-soccer-store-images.sh --frame    # Only re-frame existing raw screenshots
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

if ! command -v flutter >/dev/null 2>&1 && [[ -d "/Users/toddtarbox/development/flutter/bin" ]]; then
  export PATH="/Users/toddtarbox/development/flutter/bin:$PATH"
fi

MODE="${1:-full}"

echo "⚽ TeamSync Soccer — Store Image Generator"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

if [[ "$MODE" != "--frame" ]]; then
  echo "📸 Step 1/2: Rendering raw phone (1290x2796), tablet (2048x2732) & iPhone Duo (1398x2034 / 2007x2853) Soccer screens..."
  flutter test test/screenshots/generate_soccer_screenshots_test.dart
else
  echo "⏩ Step 1/2: Skipping raw screenshot capture (--frame mode)..."
fi

echo ""
echo "🖼️  Step 2/2: Compositing device frames, headlines & store sizes..."
python3 scripts/generate_soccer_store_images.py

echo ""
echo "✨ Done! All store assets are ready in: screenshots/soccer/store_ready/"
