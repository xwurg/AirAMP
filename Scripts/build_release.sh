#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AirAMP"
VERSION="${1:-1.0.2}"
ARCH="$(uname -m)"
OUT_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$OUT_DIR/$APP_NAME.app"
ZIP_NAME="$APP_NAME-$VERSION-macos-$ARCH.zip"
ZIP_PATH="$OUT_DIR/$ZIP_NAME"
SHA_PATH="$ZIP_PATH.sha256"

# 1. Build the release .app bundle
AIRAMP_VERSION="$VERSION" "$PROJECT_DIR/Scripts/build_app.sh"

# 2. Package with ditto so macOS bundle metadata, symlinks & code signature stay intact
rm -f "$ZIP_PATH" "$SHA_PATH"
echo "==> Packaging $ZIP_NAME..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# 3. Generate SHA-256 checksum
(cd "$OUT_DIR" && shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256")

echo "==> Release artifacts ready:"
ls -lh "$ZIP_PATH" "$SHA_PATH"
cat "$SHA_PATH"
