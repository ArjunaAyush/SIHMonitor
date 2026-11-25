#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SIH Monitor"
BUNDLE_ID="com.ayush.SIHMonitor"
EXECUTABLE_NAME="SIHMonitorApp"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "Building $EXECUTABLE_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$EXECUTABLE_NAME"

if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Built executable not found at $BIN_PATH" >&2
  exit 1
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$EXECUTABLE_NAME"

# Generate AppIcon.icns using Swift + AppKit + iconutil so the bundle has a crisp native icon.
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(px)
    let inset = s * 0.06
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.07, green: 0.14, blue: 0.34, alpha: 1.0),
        NSColor(calibratedRed: 0.03, green: 0.07, blue: 0.19, alpha: 1.0)
    ])!
    gradient.draw(in: path, angle: -90)

    // Subtle saffron accent arc + inner badge
    NSColor(calibratedRed: 1.0, green: 0.56, blue: 0.15, alpha: 1.0).setStroke()
    let arcPath = NSBezierPath()
    arcPath.lineWidth = max(1.5, s * 0.065)
    arcPath.lineCapStyle = .round
    arcPath.appendArc(
        withCenter: NSPoint(x: s * 0.5, y: s * 0.52),
        radius: s * 0.26,
        startAngle: 20,
        endAngle: 230
    )
    arcPath.stroke()

    // Crisp green live-monitor dot
    let dotRadius = s * 0.08
    let dotCenter = NSPoint(x: s * 0.72, y: s * 0.72)
    let dotRect = NSRect(
        x: dotCenter.x - dotRadius,
        y: dotCenter.y - dotRadius,
        width: dotRadius * 2,
        height: dotRadius * 2
    )
    NSColor(calibratedRed: 0.22, green: 0.85, blue: 0.48, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    // Clock hands in white
    NSColor.white.setStroke()
    let hands = NSBezierPath()
    hands.lineWidth = max(1.5, s * 0.055)
    hands.lineCapStyle = .round
    hands.move(to: NSPoint(x: s * 0.5, y: s * 0.52))
    hands.line(to: NSPoint(x: s * 0.5, y: s * 0.68))
    hands.move(to: NSPoint(x: s * 0.5, y: s * 0.52))
    hands.line(to: NSPoint(x: s * 0.62, y: s * 0.45))
    hands.stroke()

    NSGraphicsContext.restoreGraphicsState()

    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename))
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSUserNotificationAlertStyle</key>
    <string>alert</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built app bundle: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
  DEST="/Applications/$APP_NAME.app"
  rm -rf "$DEST"
  cp -R "$APP_BUNDLE" "$DEST"
  codesign --force --deep --sign - "$DEST"
  echo "Installed to $DEST"
fi
