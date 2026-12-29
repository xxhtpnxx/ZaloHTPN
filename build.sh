#!/usr/bin/env bash
# Build file .deb rootless trên Linux. Cần: clang, lld, dpkg-deb, git.
set -euo pipefail
cd "$(dirname "$0")"

SDK="${SDK:-$PWD/.sdk/iPhoneOS16.5.sdk}"
if [ ! -d "$SDK" ]; then
  git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks .sdk
  git -C .sdk sparse-checkout set iPhoneOS16.5.sdk
fi

NAME=ZaloHTPN
PACKAGE=$(sed -n 's/^Package: //p' control)
VERSION=$(sed -n 's/^Version: //p' control)
rm -rf build packages && mkdir -p build packages

# Zalo là app App Store nên chạy arm64, kể cả trên máy A12 trở lên.
clang -target arm64-apple-ios15.0 -isysroot "$SDK" -fobjc-arc -Os "-DHT_VERSION=@\"$VERSION\"" \
  -Wall -Wextra -Wno-unused-parameter -Werror=objc-method-access \
  -Werror=incompatible-pointer-types -Werror=unguarded-availability-new \
  -fuse-ld=lld -dynamiclib \
  -install_name "/var/jb/Library/MobileSubstrate/DynamicLibraries/$NAME.dylib" \
  -Wl,-adhoc_codesign \
  -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
  -framework LocalAuthentication -framework PhotosUI -framework Photos -framework UniformTypeIdentifiers -framework UserNotifications -framework ImageIO -lsqlite3 \
  -o "build/$NAME.dylib" Sources/*.m Sources/*.c

ROOT=build/root
DEST="$ROOT/var/jb/Library/MobileSubstrate/DynamicLibraries"
mkdir -p "$DEST" "$ROOT/DEBIAN"
cp "build/$NAME.dylib" "$NAME.plist" "$DEST/"
cp control "$ROOT/DEBIAN/control"
find "$ROOT" -type d -exec chmod 755 {} +
find "$ROOT" -type f -exec chmod 644 {} +
chmod 755 "$DEST/$NAME.dylib"

# DebHTPN đọc mã tweak và số phiên bản từ tên file này.
DEB="packages/${PACKAGE}_${VERSION}_iphoneos-arm64.deb"
dpkg-deb --root-owner-group -Zxz -b "$ROOT" "$DEB"
echo "Xong: $DEB"
