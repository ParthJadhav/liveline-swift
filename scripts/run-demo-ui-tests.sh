#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: scripts/run-demo-ui-tests.sh <major[.minor]|latest> <artifact-dir> <artifact-name>" >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT_DIR/Examples/LivelineDemo/LivelineDemo.xcodeproj"
RUNTIME_VERSION="$1"
ARTIFACT_DIR="$2"
ARTIFACT_NAME="$3"
TEMP_ROOT="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
DERIVED_DATA="$TEMP_ROOT/LivelineDemoUITestDerivedData-$ARTIFACT_NAME"

mkdir -p "$ARTIFACT_DIR"
xcrun simctl list devices available -j > "$ARTIFACT_DIR/devices.json"

python3 - \
  "$ARTIFACT_DIR/devices.json" \
  "$ARTIFACT_DIR/destination.txt" \
  "$RUNTIME_VERSION" <<'PY'
import json
import pathlib
import re
import sys

source = pathlib.Path(sys.argv[1])
destination = pathlib.Path(sys.argv[2])
requested_runtime = sys.argv[3]
payload = json.loads(source.read_text())
candidates = []
for runtime_id, devices in payload.get("devices", {}).items():
    match = re.search(r"SimRuntime\.iOS-(\d+)(?:-(\d+))?", runtime_id)
    if not match:
        continue
    version = (int(match.group(1)), int(match.group(2) or 0))
    for device in devices:
        if device.get("isAvailable", True) and device.get("name", "").startswith("iPhone"):
            candidates.append(
                {
                    "version": version,
                    "name": device["name"],
                    "udid": device["udid"],
                    "runtime": runtime_id,
                }
            )

if requested_runtime != "latest":
    requested_version = tuple(map(int, requested_runtime.split(".")))
    candidates = [
        candidate
        for candidate in candidates
        if candidate["version"][:len(requested_version)] == requested_version
    ]

if not candidates:
    raise SystemExit(f"No available iPhone simulator was found for runtime {requested_runtime}")


def device_score(candidate):
    name = candidate["name"]
    preferred_phone = 2 if "Pro" in name and "Max" not in name else 1
    return candidate["version"], preferred_phone, name


selected = max(candidates, key=device_score)
destination.write_text(
    f"{selected['udid']}|{selected['runtime']}|{selected['name']}\n"
)
PY

IFS='|' read -r device_id runtime_id device_name < "$ARTIFACT_DIR/destination.txt"
echo "Running LivelineDemoUITests on $device_name ($runtime_id)"

# Begin migration while Xcode loads the project. A single test action builds
# and runs the suite, so we only resolve the destination and package once.
boot_log="$ARTIFACT_DIR/$ARTIFACT_NAME-boot.log"
xcrun simctl bootstatus "$device_id" -b > "$boot_log" 2>&1 &
boot_pid=$!

test_log="$ARTIFACT_DIR/$ARTIFACT_NAME-test.log"
result_bundle="$ARTIFACT_DIR/$ARTIFACT_NAME.xcresult"

set +e
xcodebuild -quiet test \
  -project "$PROJECT" \
  -scheme LivelineDemo \
  -destination "platform=iOS Simulator,id=$device_id" \
  -derivedDataPath "$DERIVED_DATA" \
  -resultBundlePath "$result_bundle" \
  -enableCodeCoverage NO \
  -parallel-testing-enabled NO \
  COMPILER_INDEX_STORE_ENABLE=NO \
  -only-testing:LivelineDemoUITests \
  2>&1 | tee "$test_log"
test_status=$?
set -e

boot_status=0
wait "$boot_pid" || boot_status=$?
if [[ $boot_status -ne 0 ]]; then
  cat "$boot_log" >&2
  exit "$boot_status"
fi
if [[ $test_status -ne 0 ]]; then
  xcrun simctl io "$device_id" screenshot \
    "$ARTIFACT_DIR/$ARTIFACT_NAME-failure.png" || true
  xcrun simctl spawn "$device_id" log show \
    --last 5m \
    --style compact \
    --predicate 'process == "LivelineDemo" OR process == "LivelineDemoUITests-Runner"' \
    > "$ARTIFACT_DIR/$ARTIFACT_NAME-simulator.log" 2>&1 || true
  exit "$test_status"
fi
