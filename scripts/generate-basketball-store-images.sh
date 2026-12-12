#!/usr/bin/env bash
# ==============================================================================
# TeamSync Basketball - Automated App Store & Google Play Image Generator
#
# Usage:
#   ./scripts/generate-basketball-store-images.sh            # Full pipeline (headless capture + framing)
#   ./scripts/generate-basketball-store-images.sh --frame    # Only re-frame existing raw screenshots
#   ./scripts/generate-basketball-store-images.sh --live     # Capture from a booted simulator via flutter drive + frame
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

if ! command -v flutter >/dev/null 2>&1 && [[ -d "/Users/toddtarbox/development/flutter/bin" ]]; then
  export PATH="/Users/toddtarbox/development/flutter/bin:$PATH"
fi

MODE="${1:-full}"

echo "🏀 TeamSync Basketball — Store Image Generator"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

if [[ "$MODE" == "--live" ]]; then
  echo "📱 Step 1/2: Capturing live screenshots via flutter drive (main_basketball.dart)..."
  if command -v xcrun >/dev/null 2>&1; then
    xcrun simctl status_bar booted override \
      --time "9:41" \
      --dataNetwork wifi \
      --wifiMode active \
      --wifiBars 3 \
      --batteryState charged \
      --batteryLevel 100 2>/dev/null || true
  fi
  SCREENSHOT_DEVICE_DIR="phone" flutter drive \
    --flavor basketball \
    --target=integration_test/basketball_screenshots_test.dart \
    --driver=test_driver/integration_test.dart
elif [[ "$MODE" != "--frame" ]]; then
  echo "📸 Step 1/2: Rendering raw phone (1290x2796), tablet (2048x2732) & iPhone Duo (1398x2034 / 2007x2853) Basketball screens..."
  flutter test test/screenshots/generate_basketball_screenshots_test.dart
else
  echo "⏩ Step 1/2: Skipping raw screenshot capture (--frame mode)..."
fi

echo ""
echo "🖼️  Step 2/2: Compositing device frames, headlines & store sizes..."
python3 scripts/generate_basketball_store_images.py

echo ""
echo "✨ Done! All store assets are ready in: screenshots/basketball/store_ready/"
