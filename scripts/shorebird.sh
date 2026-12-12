#!/bin/bash
# Shorebird Release & OTA Patch Helper for TeamSync (Soccer & Basketball, Android & iOS)
#
# Usage:
#   ./scripts/shorebird.sh [release|patch] [android|ios|mobile|all] [soccer|basketball|all] [extra shorebird flags...]
#   ./scripts/shorebird.sh [release|patch] [soccer|basketball|all] [extra shorebird flags...]   # Defaults platform to 'mobile' (Android + iOS)
#   ./scripts/shorebird.sh                                                                      # Interactive prompt

set -e

export PATH="$HOME/.shorebird/bin:$PATH"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

GREEN='\033[0;32m'
BLUE='\033[0;34m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

ACTION=${1:-""}

if [[ "$ACTION" == "-h" || "$ACTION" == "--help" || "$ACTION" == "help" ]]; then
  echo "Usage:"
  echo "  $0 [release|patch] [android|ios|mobile|all] [soccer|basketball|all] [extra shorebird args...]"
  echo "  $0 [release|patch] [soccer|basketball|all] [extra shorebird args...]   (builds both Android & iOS)"
  echo "  $0                                                                     (interactive menu)"
  echo ""
  echo "Examples:"
  echo "  $0 release android basketball"
  echo "  $0 release mobile all"
  echo "  $0 patch android soccer"
  echo "  $0 patch mobile basketball --release-version=1.14.8+154"
  exit 0
fi

if ! command -v shorebird &> /dev/null; then
  echo -e "${RED}❌ Error: shorebird CLI not found in PATH (checked $HOME/.shorebird/bin)${NC}"
  echo "   Install with: curl -fsSL https://shorebird.dev/install.sh | bash"
  exit 1
fi

# Interactive mode if no arguments given
if [ -z "$ACTION" ]; then
  echo -e "${BLUE}🐦 TeamSync Shorebird Release & Patch Manager${NC}"
  echo ""
  echo "Choose a Shorebird action:"
  echo -e "  ${GREEN}1${NC} - Patch   (OTA code push to existing release)"
  echo -e "  ${GREEN}2${NC} - Release (Shorebird build + upload to App Store / Google Play)"
  echo ""
  read -p "$(echo -e ${YELLOW}Enter action choice [1-2]: ${NC})" -n 1 -r
  echo ""
  case $REPLY in
    1) ACTION="patch" ;;
    2) ACTION="release" ;;
    *) echo "Invalid choice. Exiting."; exit 1 ;;
  esac

  echo ""
  echo "Choose app flavor:"
  echo -e "  ${GREEN}1${NC} - Basketball (TeamSync Basketball)"
  echo -e "  ${GREEN}2${NC} - Soccer     (TeamSync Soccer)"
  echo -e "  ${GREEN}3${NC} - Both       (Soccer & Basketball)"
  echo ""
  read -p "$(echo -e ${YELLOW}Enter app choice [1-3]: ${NC})" -n 1 -r
  echo ""
  case $REPLY in
    1) FLAVOR="basketball" ;;
    2) FLAVOR="soccer" ;;
    3) FLAVOR="all" ;;
    *) echo "Invalid choice. Exiting."; exit 1 ;;
  esac

  echo ""
  echo "Choose target platform(s):"
  echo -e "  ${GREEN}1${NC} - Both (Android & iOS)"
  echo -e "  ${GREEN}2${NC} - Android only"
  echo -e "  ${GREEN}3${NC} - iOS only"
  echo ""
  read -p "$(echo -e ${YELLOW}Enter platform choice [1-3]: ${NC})" -n 1 -r
  echo ""
  case $REPLY in
    1) PLATFORM="mobile" ;;
    2) PLATFORM="android" ;;
    3) PLATFORM="ios" ;;
    *) echo "Invalid choice. Exiting."; exit 1 ;;
  esac
else
  shift
  case "$ACTION" in
    release|shorebird-release|sb-release)
      ACTION="release"
      ;;
    patch|shorebird-patch|sb-patch)
      ACTION="patch"
      ;;
    *)
      echo -e "${RED}❌ Invalid Shorebird action: $ACTION (expected 'release' or 'patch')${NC}"
      exit 1
      ;;
  esac

  NEXT_ARG=${1:-"mobile"}
  case "$NEXT_ARG" in
    soccer|basketball|all)
      PLATFORM="mobile"
      FLAVOR="$NEXT_ARG"
      shift || true
      ;;
    android|ios|mobile)
      PLATFORM="$NEXT_ARG"
      shift || true
      FLAVOR=${1:-"all"}
      shift || true
      ;;
    *)
      echo -e "${RED}❌ Invalid platform or flavor: $NEXT_ARG${NC}"
      exit 1
      ;;
  esac
fi

# Forward any remaining flags (e.g. --release-version=..., --track=..., --dry-run) via SHOREBIRD_ARGS
# and intercept build script flags so they aren't passed to shorebird CLI
EXTRA_SB_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --no-upload|--no-deploy|--skip-upload|--skip-deploy)
      export SKIP_STORE_UPLOAD=1
      ;;
    --no-bump|--skip-bump)
      export SKIP_VERSION_BUMP=1
      ;;
    --major)
      export BUMP_TYPE="major"
      ;;
    --minor)
      export BUMP_TYPE="minor"
      ;;
    --patch)
      export BUMP_TYPE="patch"
      ;;
    --build-only)
      export BUMP_TYPE="build-only"
      ;;
    *)
      EXTRA_SB_ARGS+=("$arg")
      ;;
  esac
done

if [ ${#EXTRA_SB_ARGS[@]} -gt 0 ]; then
  export SHOREBIRD_ARGS="${EXTRA_SB_ARGS[*]}"
fi

exec "$SCRIPT_DIR/build.sh" "$PLATFORM" "$FLAVOR" "shorebird-${ACTION}"
