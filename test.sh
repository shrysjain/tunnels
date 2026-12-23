#!/bin/bash
set -euo pipefail
task_source_dir="$(cd "$(dirname "$0")" && pwd)"
task_test_dir="$task_source_dir/.build/tests"
mkdir -p "$task_test_dir/module-cache"
swiftc -swift-version 6 -parse-as-library -module-cache-path "$task_test_dir/module-cache" \
    "$task_source_dir/Sources/Tunnels/VPN.swift" "$task_source_dir/Tests/StateTests.swift" \
    -o "$task_test_dir/checks" -framework SystemConfiguration
"$task_test_dir/checks"
