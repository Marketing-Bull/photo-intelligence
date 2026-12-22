#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python="$project_root/.venv/bin/python"
if [[ ! -x "$python" ]]; then
    echo "Set up the project Python environment as shown in README.md." >&2
    exit 1
fi

mode="${1:-run}"
case "$mode" in
    probe|search|find|filters|serve|--library|--help|-h)
        exec "$python" "$project_root/photo_intelligence.py" "$@"
        ;;
    run|--build|--verify|--debug|--logs) ;;
    *)
        echo "Usage: $0 [--build|--verify|--debug|--logs|probe|search]" >&2
        exit 2
        ;;
esac

cd "$project_root"
app_name=PhotoIntelligence
bundle_id=local.photointelligence.mac
bundle="$project_root/dist/Photo Intelligence.app"
binary="$bundle/Contents/MacOS/$app_name"

mkdir -p "$project_root/.build/cache"
export CLANG_MODULE_CACHE_PATH="$project_root/.build/cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$project_root/.build/cache"
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift_options=(--manifest-cache local --cache-path "$project_root/.build/cache"
    --config-path "$project_root/.build/config" --security-path "$project_root/.build/security")
if [[ "${CODEX_SANDBOX:-}" == "seatbelt" ]]; then
    # The existing workspace sandbox does not allow SwiftPM to nest a second one.
    swift_options+=(--disable-sandbox)
fi
xcrun swift build "${swift_options[@]}"
build_path="$(xcrun swift build "${swift_options[@]}" --show-bin-path)"

if [[ "$mode" != "--build" ]]; then
    /usr/bin/pkill -x "$app_name" >/dev/null 2>&1 || true
fi
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
install -m 755 "$build_path/$app_name" "$binary"
install -m 755 "$build_path/AppleVisionWorker" "$bundle/Contents/MacOS/AppleVisionWorker"
install -m 644 photo_intelligence.py "$bundle/Contents/Resources/photo_intelligence.py"
install -m 644 content_ideas.py "$bundle/Contents/Resources/content_ideas.py"
install -m 644 local_vision.py visual_media.py "$bundle/Contents/Resources/"
install -m 644 moment_index.py shot_analysis.py corrections.py retrieval.py "$bundle/Contents/Resources/"
install -m 644 story_templates.py story_planner.py "$bundle/Contents/Resources/"
install -m 644 reel_formats.json "$bundle/Contents/Resources/reel_formats.json"
install -m 644 Assets/AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$app_name</string>
    <key>CFBundleIdentifier</key><string>$bundle_id</string>
    <key>CFBundleName</key><string>Photo Intelligence</string>
    <key>CFBundleDisplayName</key><string>Photo Intelligence</string>
    <key>CFBundleIconFile</key><string>AppIcon.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleVersion</key><string>15</string>
    <key>CFBundleShortVersionString</key><string>0.14.11</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
/usr/bin/codesign --force --sign - "$bundle"
touch "$bundle"

case "$mode" in
    --build) printf '%s\n' "$bundle" ;;
    --debug) exec lldb -- "$binary" ;;
    --logs)
        /usr/bin/open -n "$bundle"
        exec /usr/bin/log stream --info --style compact --predicate "process == '$app_name'"
        ;;
    --verify)
        /usr/bin/open -n "$bundle"
        sleep 1
        /usr/bin/pgrep -x "$app_name" >/dev/null
        ;;
    run) exec /usr/bin/open -n "$bundle" ;;
esac
