#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AirAMP"
BUNDLE_ID="dev.airamp.app"
APP_VERSION="${AIRAMP_VERSION:-1.0.2}"
OUT_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$OUT_DIR/$APP_NAME.app"
BUNDLED_HTTPD="$OUT_DIR/bin/airamp-httpd"
BUNDLED_PMA="$OUT_DIR/cache/phpmyadmin.tar.gz"
SIGN_IDENTITY="${AIRAMP_SIGN_IDENTITY:--}"

# Select compatible SDK (macOS 27.2 CLT omits SwiftUIMacros plugin; MacOSX26.5.sdk compiles cleanly everywhere)
if [ -z "${SDKROOT:-}" ]; then
    if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
        export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    fi
fi

echo "==> Building $APP_NAME (release)..."
cd "$PROJECT_DIR"
swift build -c release --disable-sandbox

BIN_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/$APP_NAME"
if [ ! -x "$BIN_PATH" ]; then
    echo "Error: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Creating $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Build & bundle self-contained Apache 2.4 (airamp-httpd) so Apache legitimately inherits
# AirAMP.app's macOS TCC folder permissions (Desktop, Documents, Downloads, External Drives)
if [ ! -x "$BUNDLED_HTTPD" ]; then
    echo "==> Building bundled self-contained Apache 2.4..."
    "$PROJECT_DIR/Scripts/build_apache.sh" "$BUNDLED_HTTPD"
fi
cp "$BUNDLED_HTTPD" "$APP_BUNDLE/Contents/MacOS/airamp-httpd"
chmod +x "$APP_BUNDLE/Contents/MacOS/airamp-httpd"

# Generate crisp .icns app icon directly
swift "$PROJECT_DIR/Scripts/generate_icon.swift" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

# Pre-bundle latest official phpMyAdmin (all-languages) so /phpMyAdmin works offline out of the box
if [ ! -f "$BUNDLED_PMA" ]; then
    mkdir -p "$(dirname "$BUNDLED_PMA")"
    PMA_VER="$(curl -fsSL https://www.phpmyadmin.net/home_page/version.json | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])' 2>/dev/null || echo "5.2.3")"
    echo "==> Downloading phpMyAdmin $PMA_VER (all-languages) for bundling..."
    curl -fsSL "https://files.phpmyadmin.net/phpMyAdmin/$PMA_VER/phpMyAdmin-$PMA_VER-all-languages.tar.gz" -o "$BUNDLED_PMA"
fi
cp "$BUNDLED_PMA" "$APP_BUNDLE/Contents/Resources/phpmyadmin.tar.gz"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSDesktopFolderUsageDescription</key>
    <string>AirAMP needs access to your Desktop folder so Apache and PHP can serve websites stored there.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>AirAMP needs access to your Documents folder so Apache and PHP can serve websites stored there.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>AirAMP needs access to your Downloads folder so Apache and PHP can serve websites stored there.</string>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>AirAMP needs access to external drives so Apache and PHP can serve websites stored there.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

echo "==> Code signing $APP_BUNDLE (identity: $SIGN_IDENTITY)..."
codesign --force --sign "$SIGN_IDENTITY" "$APP_BUNDLE/Contents/MacOS/airamp-httpd"
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"

echo "==> Done! App bundle ready at: $APP_BUNDLE"
ls -lh "$APP_BUNDLE/Contents/MacOS/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/airamp-httpd"
