#!/bin/bash
# Quick setup for convenient aliases

# Get the absolute path to the project root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

SHELL_RC=""

# Detect shell
if [ -n "$ZSH_VERSION" ]; then
  SHELL_RC="$HOME/.zshrc"
elif [ -n "$BASH_VERSION" ]; then
  SHELL_RC="$HOME/.bashrc"
else
  echo "Unknown shell. Please add aliases manually."
  exit 1
fi

echo "🔧 Setting up convenient aliases in $SHELL_RC"
echo "📁 Project root: $PROJECT_ROOT"
echo ""

# Remove old aliases if they exist
sed -i.bak '/alias commit=/d' "$SHELL_RC" 2>/dev/null
sed -i.bak '/alias build-mobile=/d' "$SHELL_RC" 2>/dev/null
sed -i.bak '/alias deploy-mobile=/d' "$SHELL_RC" 2>/dev/null
sed -i.bak '/alias deploy-web=/d' "$SHELL_RC" 2>/dev/null
sed -i.bak '/alias sb-release=/d' "$SHELL_RC" 2>/dev/null
sed -i.bak '/alias sb-patch=/d' "$SHELL_RC" 2>/dev/null
rm -f "$SHELL_RC.bak"

# Add new aliases with absolute paths
echo "alias commit='$PROJECT_ROOT/scripts/smart-commit.sh'" >> "$SHELL_RC"
echo "✅ Added 'commit' alias"

echo "alias build-mobile='$PROJECT_ROOT/scripts/quick-build.sh'" >> "$SHELL_RC"
echo "✅ Added 'build-mobile' alias"

echo "alias deploy-mobile='$PROJECT_ROOT/scripts/deploy-mobile.sh'" >> "$SHELL_RC"
echo "✅ Added 'deploy-mobile' alias"

echo "alias deploy-web='$PROJECT_ROOT/scripts/deploy-web.sh'" >> "$SHELL_RC"
echo "✅ Added 'deploy-web' alias"

echo "alias sb-release='$PROJECT_ROOT/scripts/shorebird.sh release'" >> "$SHELL_RC"
echo "✅ Added 'sb-release' alias"

echo "alias sb-patch='$PROJECT_ROOT/scripts/shorebird.sh patch'" >> "$SHELL_RC"
echo "✅ Added 'sb-patch' alias"

echo ""
echo "🎉 Aliases configured!"
echo ""
echo "📝 Added aliases:"
echo "   commit        - Run smart-commit.sh"
echo "   build-mobile  - Run quick-build.sh"
echo "   deploy-mobile - Run deploy-mobile.sh"
echo "   deploy-web    - Run deploy-web.sh"
echo "   sb-release    - Run shorebird.sh release"
echo "   sb-patch      - Run shorebird.sh patch"
echo ""
echo "⚡ To use immediately, run:"
echo "   source $SHELL_RC"
echo ""
echo "Or open a new terminal window."

