#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B scripts/audit.py --local
python3 -B -m unittest discover -s scripts/quality
target=${1:-WAGhackTests}
record_test() {
    if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        python3 -B scripts/checkpoint.py --test "$target $1" >/dev/null
    fi
}
record_test "実行中"
work=$(mktemp -d /private/tmp/yorimichi-tests.XXXXXXXX)
device=""
cleanup() {
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" 2>/dev/null || true
        xcrun simctl delete "$device" || echo "一時端末の削除に失敗 $device" >&2
    fi
    if [[ "$work" == /private/tmp/yorimichi-tests.???????? ]]; then
        rm -rf "$work/build"
    fi
    echo "検証ログ $work/test.log"
}
trap cleanup EXIT
device=$(xcrun simctl create YorimichiTests "${DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro}" "${RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-5}")
echo "検証ログ $work/test.log"
if xcodebuild test -project WAGhack/WAGhack.xcodeproj -scheme WAGhack -destination "id=$device" \
  -derivedDataPath "$work/build" -parallel-testing-enabled NO \
  "-only-testing:$target" 2>&1 | tee "$work/test.log"; then
    record_test "成功 $work/test.log"
else
    record_test "失敗 $work/test.log"
    exit 1
fi
