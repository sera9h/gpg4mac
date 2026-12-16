#!/bin/sh
# Builds GPG4Mac.app in ./build. Usage: ./scripts/build-app.sh
set -eu
cd "$(dirname "$0")/.."

APP=build/GPG4Mac.app
VERSION=1.0.0

# Newer macOS SDKs turn SwiftUI's @State into a macro whose plugin ships only
# with Xcode, so with the Command Line Tools alone the build fails on every
# @State. Unless SDKROOT is already set, use the newest installed SDK that
# can compile a small @State view.
pick_sdk() {
    [ -n "${SDKROOT:-}" ] && return 0
    probe_dir=$(mktemp -d)
    trap 'rm -rf "$probe_dir"' EXIT
    cat > "$probe_dir/probe.swift" <<'EOF'
import SwiftUI
struct Probe: View {
    @State private var n = 0
    var body: some View { Text("\(n)").onAppear { n = 1 } }
}
EOF
    target="$(uname -m)-apple-macos14.0"
    default_sdk=$(xcrun --show-sdk-path 2>/dev/null || true)
    sdk_dir="$(xcode-select -p 2>/dev/null)/SDKs"
    {
        echo "$default_sdk"
        if [ -d "$sdk_dir" ]; then
            for sdk in "$sdk_dir"/MacOSX[0-9]*.sdk; do
                [ -d "$sdk" ] && [ ! -L "$sdk" ] && echo "$sdk"
            done | sort -rV
        fi
    } | while IFS= read -r sdk; do
        [ -n "$sdk" ] || continue
        if swiftc -sdk "$sdk" -target "$target" -typecheck "$probe_dir/probe.swift" >/dev/null 2>&1; then
            echo "$sdk"
            break
        fi
    done > "$probe_dir/chosen"
    chosen=$(cat "$probe_dir/chosen")
    rm -rf "$probe_dir"
    trap - EXIT
    if [ -z "$chosen" ]; then
        echo "warning: no installed SDK compiles SwiftUI @State; install Xcode if the build fails" >&2
    elif [ "$chosen" != "$default_sdk" ]; then
        echo "Default SDK cannot compile SwiftUI @State without Xcode; using $chosen" >&2
        SDKROOT=$chosen
        export SDKROOT
    fi
}
pick_sdk

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/GPG4Mac" "$APP/Contents/MacOS/GPG4Mac"

ICONSET=build/GPG4Mac.iconset
rm -rf "$ICONSET"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/GPG4Mac.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>GPG4Mac</string>
  <key>CFBundleDisplayName</key><string>GPG4Mac</string>
  <key>CFBundleIdentifier</key><string>io.github.sera9h.gpg4mac</string>
  <key>CFBundleExecutable</key><string>GPG4Mac</string>
  <key>CFBundleIconFile</key><string>GPG4Mac</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "Built $APP"
