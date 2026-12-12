#!/bin/bash
# Quick wrapper for bump-and-build script with sport flavor and version bump selection
#
# Usage:
#   ./scripts/quick-build.sh                     # Interactive flavor + bump selection
#   ./scripts/quick-build.sh [basketball|soccer|all]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Colors
GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${BLUE}🚀 TeamSync Quick Build & Deploy${NC}"
echo ""

FLAVOR=${1:-""}

if [ -z "$FLAVOR" ]; then
  echo "Choose an app flavor to build & deploy:"
  echo ""
  echo -e "  ${GREEN}1${NC} - Basketball (TeamSync Basketball)"
  echo -e "  ${GREEN}2${NC} - Soccer     (TeamSync Soccer)"
  echo -e "  ${GREEN}3${NC} - Both       (Soccer & Basketball)"
  echo ""
  read -p "$(echo -e ${YELLOW}Enter app choice [1-3]: ${NC})" -n 1 -r
  echo ""
  echo ""

  case $REPLY in
    1)
      FLAVOR="basketball"
      ;;
    2)
      FLAVOR="soccer"
      ;;
    3)
      FLAVOR="all"
      ;;
    *)
      echo "Invalid app choice. Exiting."
      exit 1
      ;;
  esac
fi

echo "Choose a build / release action for [$FLAVOR]:"
echo ""
echo -e "  ${GREEN}1${NC} - Patch Release (bug fix)    - Auto-bump 1.x.y → 1.x.y+1 + Shorebird build + store upload"
echo -e "  ${GREEN}2${NC} - Minor Release (features)   - Auto-bump 1.x.y → 1.x+1.0 + Shorebird build + store upload"
echo -e "  ${GREEN}3${NC} - Major Release (breaking)   - Auto-bump 1.x.y → 2.0.0   + Shorebird build + store upload"
echo -e "  ${GREEN}4${NC} - Build-only Release         - Auto-bump +N → +N+1       + Shorebird build + store upload"
echo -e "  ${GREEN}5${NC} - Shorebird Patch (OTA)      - Push OTA code patch to existing release (no version bump)"
echo ""
read -p "$(echo -e ${YELLOW}Enter choice [1-5]: ${NC})" -n 1 -r
echo ""

case $REPLY in
  1)
    exec "$SCRIPT_DIR/bump-and-build.sh" patch "$FLAVOR" shorebird-release
    ;;
  2)
    exec "$SCRIPT_DIR/bump-and-build.sh" minor "$FLAVOR" shorebird-release
    ;;
  3)
    exec "$SCRIPT_DIR/bump-and-build.sh" major "$FLAVOR" shorebird-release
    ;;
  4)
    exec "$SCRIPT_DIR/bump-and-build.sh" build-only "$FLAVOR" shorebird-release
    ;;
  5)
    echo ""
    echo "Choose platform(s) to push Shorebird OTA Patch for [$FLAVOR]:"
    echo -e "  ${GREEN}1${NC} - Both (Android & iOS)"
    echo -e "  ${GREEN}2${NC} - Android only"
    echo -e "  ${GREEN}3${NC} - iOS only"
    echo ""
    read -p "$(echo -e ${YELLOW}Enter platform choice [1-3]: ${NC})" -n 1 -r
    echo ""
    case $REPLY in
      1) SB_PLATFORM="mobile" ;;
      2) SB_PLATFORM="android" ;;
      3) SB_PLATFORM="ios" ;;
      *) echo "Invalid choice. Exiting."; exit 1 ;;
    esac
    exec "$SCRIPT_DIR/build.sh" "$SB_PLATFORM" "$FLAVOR" shorebird-patch
    ;;
  *)
    echo "Invalid choice. Exiting."
    exit 1
    ;;
esac
