#!/bin/bash
set -euo pipefail
task_source_dir="$(cd "$(dirname "$0")" && pwd)"
task_build_dir="$task_source_dir/.build/swiftpm"
task_cache_dir="$task_source_dir/.build/cache"
task_app_dir="$task_source_dir/dist/Tunnels.app"
mkdir -p "$task_build_dir/module-cache" "$task_app_dir/Contents/MacOS"
export CLANG_MODULE_CACHE_PATH="$task_build_dir/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$task_build_dir/module-cache"
swift build --package-path "$task_source_dir" --scratch-path "$task_build_dir" \
    --cache-path "$task_cache_dir" \
    --config-path "$task_source_dir/.build/config" \
    --security-path "$task_source_dir/.build/security" \
    --manifest-cache local --disable-sandbox -c release
cp "$task_build_dir/release/Tunnels" "$task_app_dir/Contents/MacOS/Tunnels"
cp "$task_source_dir/Info.plist" "$task_app_dir/Contents/Info.plist"
mkdir -p "$task_app_dir/Contents/Resources"
if [[ ! -f "$task_source_dir/Assets/AppIcon.icns" || "$task_source_dir/Tools/MakeIcon.swift" -nt "$task_source_dir/Assets/AppIcon.icns" ]]; then
    mkdir -p "$task_source_dir/.build/tools"
    swiftc -module-cache-path "$task_build_dir/module-cache" "$task_source_dir/Tools/MakeIcon.swift" -o "$task_source_dir/.build/tools/make-icon"
    "$task_source_dir/.build/tools/make-icon" "$task_source_dir/Assets"
fi
cp "$task_source_dir/Assets/AppIcon.icns" "$task_app_dir/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier dev.shrysjain.Tunnels "$task_app_dir"
printf 'Built %s\n' "$task_app_dir"
