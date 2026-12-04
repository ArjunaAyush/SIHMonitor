#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SIH Monitor"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
STAGING_DIR="$BUILD_DIR/dmg-staging"
DMG_PATH="$BUILD_DIR/SIH-Monitor.dmg"

"$ROOT_DIR/scripts/build-app.sh"

rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"

cp -R "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/Install SIH Monitor.command" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_APP="$SCRIPT_DIR/SIH Monitor.app"
DEST_APP="/Applications/SIH Monitor.app"

echo "=========================================="
echo "  SIH Monitor — Installer"
echo "=========================================="

if [[ ! -d "$SRC_APP" ]]; then
  echo "Error: Could not find 'SIH Monitor.app' next to this script." >&2
  exit 1
fi

echo "Stopping any running instance..."
pkill -x SIHMonitorApp 2>/dev/null || true

echo "Installing to /Applications/SIH Monitor.app..."
rm -rf "$DEST_APP"
cp -R "$SRC_APP" "$DEST_APP"

echo "Clearing macOS quarantine flag and applying local signature..."
xattr -cr "$DEST_APP"
codesign --force --deep --sign - "$DEST_APP"

echo "Launching SIH Monitor..."
open "$DEST_APP"

echo ""
echo "Done! Look for 'SIH' in your top-right macOS menu bar."
EOF
chmod +x "$STAGING_DIR/Install SIH Monitor.command"

cat > "$STAGING_DIR/How to Install.txt" <<'EOF'
SIH Monitor — Quick Installation
================================

Because SIH Monitor is ad-hoc signed (not Apple-notarized), macOS Gatekeeper
adds a quarantine flag to apps downloaded from the internet.

Run the included installer script in Terminal to install, clear the quarantine
flag, and launch the app in one step:

  bash "/Volumes/SIH Monitor/Install SIH Monitor.command"

Or drag "SIH Monitor.app" into "Applications", then run:

  xattr -cr "/Applications/SIH Monitor.app"
  open "/Applications/SIH Monitor.app"
EOF

echo "Creating DMG at $DMG_PATH..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"
echo "Built DMG: $DMG_PATH"
