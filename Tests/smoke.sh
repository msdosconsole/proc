#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf "$test_dir"' EXIT

xcrun clang "$project_dir/Tests/Fixture.c" -o "$test_dir/fixture"
cp "$test_dir/fixture" "$test_dir/excluded-fixture"
xcrun swiftc -D PROCESSDESK_APP -module-cache-path "$test_dir/modules" \
  "$project_dir/Core/Processes.swift" \
  "$project_dir/App/ProcessModel.swift" \
  "$project_dir/App/CloseAllIntent.swift" \
  "$project_dir/Tests/Smoke.swift" \
  -o "$test_dir/ProcessDeskSmoke"
"$test_dir/ProcessDeskSmoke" "$test_dir/fixture" "$test_dir/excluded-fixture"
