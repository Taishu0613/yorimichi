#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d /private/tmp/yorimichi-csv.XXXXXXXX)
trap 'if [[ "$work" == /private/tmp/yorimichi-csv.???????? ]]; then rm -rf "$work"; fi' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
let data = try Data(contentsOf: URL(fileURLWithPath:"LocalGovernmentCodeJapan_Knowledge.csv"))
var times = [Double]()
for i in 0...7 {
    let start = DispatchTime.now().uptimeNanoseconds
    let records = try MunicipalityMasterImporter().records(from: data)
    let time = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    if i == 0 { print("records", records.count, "bytes", data.count) }
    else { times.append(time) }
}
print("CSV ms", times, "median", times.sorted()[3])
SWIFT
swiftc -version
swiftc -swift-version 6 -O -module-cache-path "$work/modules" \
  WAGhack/WAGhack/Services/{CSVParser,MunicipalityMasterImporter}.swift "$work/main.swift" -o "$work/bench"
"$work/bench"
