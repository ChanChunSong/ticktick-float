#!/usr/bin/env bash
set -euo pipefail

APP_NAME="TickTickFloat"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"
cp Info.plist "${CONTENTS_DIR}/Info.plist"

swiftc \
  -O \
  -parse-as-library \
  -framework SwiftUI \
  -framework AppKit \
  Sources/TickTickFloat/*.swift \
  -o "${MACOS_DIR}/${APP_NAME}"

echo "Built ${APP_BUNDLE} successfully."
