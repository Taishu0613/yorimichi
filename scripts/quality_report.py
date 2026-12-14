#!/usr/bin/env python3
"""機械で確認できる数値と型名の参照候補をJSONで返す。"""
import argparse
import json
import re
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--impact', help='型名または変更したSwiftファイル名')
parser.add_argument('--log', type=Path, help='xcodebuildのログ')
parser.add_argument('--baseline', type=Path, help='前回のJSON')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
source = root/'WAGhack/WAGhack'
files = sorted(source.rglob('*.swift'))
if not files:
    parser.error('本体ソースがありません')
contents = {p: p.read_text() for p in files}
lines = {str(p.relative_to(root)):len(t.splitlines()) for p,t in contents.items()}
large = {p:n for p,n in lines.items() if n >= 1000}
metrics = dict(files=len(files), lines=sum(lines.values()), large_files=len(large),
               detached_candidates=sum(t.count('Task.detached') for t in contents.values()),
               tests=sum(t.read_text().count('@Test') for t in (root/'WAGhack/WAGhackTests').rglob('*.swift')))
result = dict(metrics=metrics, large_files=large)
if args.log:
    log = args.log.read_text(errors='replace')
    messages = {line.split('/WAGhack/WAGhack/')[-1] for line in log.splitlines()
                if '/WAGhack/WAGhack/' in line and ': warning:' in line}
    metrics['warnings_seen'] = len(messages)
    result['test_outcome'] = 'passed' if '** TEST SUCCEEDED **' in log else 'unconfirmed'
    result['skipped_lines'] = len(re.findall(r'Test .* skipped\.$', log, re.M))
if args.baseline:
    old = json.loads(args.baseline.read_text())['metrics']
    result['delta'] = {k:n-old[k] for k,n in metrics.items() if k in old}
if args.impact:
    identifier = Path(args.impact).stem
    pattern = re.compile(r'\b'+re.escape(identifier)+r'\b')
    result['references'] = [str(p.relative_to(root)) for p in sorted((root/'WAGhack').rglob('*.swift'))
                            if pattern.search(p.read_text())]
print(json.dumps(result, indent=2, ensure_ascii=False))
