#!/usr/bin/env python3
"""Macの一時SwiftDataストアで訪問保存を測定。詳細はvisit_benchmark/README.mdを参照。"""
from pathlib import Path
from statistics import median
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "WAGhack/WAGhack"
FILES = [
    "Models/Municipality.swift", "Models/SavedPlace.swift", "Models/VisitedPrefecture.swift",
    "Features/Map/MapVisitRecorder.swift", "Shared/Exploration/ExplorationProgress.swift",
    "Shared/Exploration/ExplorationModelAdapter.swift", "Services/CSVParser.swift",
    "Services/MunicipalityMasterImporter.swift",
]
BASELINE_MS = {(10, "repeat"): 0.888, (10, "first"): 2.432,
               (1000, "repeat"): 1.040, (1000, "first"): 3.472}


def report(samples):
    slower = False
    for key, baseline in BASELINE_MS.items():
        times = samples[key]
        if len(times) != 18:
            raise ValueError(f"{key} の計測数が不正です")
        value = median(times)
        ratio = value / baseline
        print(*key, f"n=18 中央値 {value:.3f} ms 範囲 {min(times):.3f}〜{max(times):.3f} ms "
                    f"基準 {baseline:.3f} ms 比率 {ratio:.2f}倍")
        slower |= ratio >= 2
    if slower:
        raise SystemExit("基準の2倍以上の時間を検出。ほかの処理を止めて再計測してください。")


def main():
    samples = {key: [] for key in BASELINE_MS}
    with tempfile.TemporaryDirectory(prefix="yorimichi-visits-", dir="/private/tmp") as work:
        binary = Path(work) / "bench"
        subprocess.run(["swiftc", "-version"], check=True)
        subprocess.run(["swiftc", "-O", "-whole-module-optimization", "-swift-version", "6",
                        "-module-cache-path", Path(work) / "modules",
                        ROOT / "scripts/visit_benchmark/main.swift", *(SOURCE / f for f in FILES),
                        "-o", binary], cwd=ROOT, check=True)
        for _ in range(2):
            output = subprocess.check_output([binary], cwd=ROOT, text=True)
            for line in output.splitlines():
                if line.startswith("VISIT "):
                    _, size, kind, index, milliseconds = line.split()
                    if index != "0":
                        samples[int(size), kind].append(float(milliseconds))
    report(samples)


if __name__ == "__main__":
    main()
