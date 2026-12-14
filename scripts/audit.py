#!/usr/bin/env python3
"""コードを実行せず、構成の欠落とレビュー候補を分けて報告する。"""
from quality.master import check
import json
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
errors = []
for name in ['AGENTS.md','CLAUDE.md','README.md','docs/ARCHITECTURE.md','docs/DATA_FLOW.md',
             'docs/TESTING.md','docs/KNOWN_ISSUES.md','docs/PERFORMANCE.md','docs/RELEASE.md']:
    path = root / name
    if not path.is_file():
        errors.append(name)
        continue
    for target in re.findall(r'\]\(([^)#\s]+\.md)\)', path.read_text()):
        if '://' not in target and not (path.parent / target).is_file():
            errors.append(f'{name} → {target}')

errors.extend(check(root / 'LocalGovernmentCodeJapan_Knowledge.csv'))

if '--local' in sys.argv:
    data = root / 'BoundaryData/generated/BoundaryData'
    manifest = data / 'manifest.json'
    if not manifest.is_file():
        errors.append('境界データ未生成。BoundaryData/README.md を参照')
    else:
        files = json.loads(manifest.read_text())['files']
        if not files:
            errors.append('境界ファイル一覧が空')
        for entry in files:
            if not (data / entry['path']).is_file():
                errors.append(entry['path'])

sources = sorted((root / 'WAGhack/WAGhack').rglob('*.swift'))
if not sources:
    errors.append('Swiftソースが見つかりません')
for source in sources:
    lines = source.read_text().splitlines()
    relative = source.relative_to(root)
    if len(lines) >= 1000:
        print('分割候補', relative, len(lines))
    for number, line in enumerate(lines, 1):
        if line.lstrip().startswith('//'):
            continue
        for pattern in ['Task.detached', '.fetch(FetchDescriptor<', 'Data(contentsOf:']:
            if pattern in line:
                print('確認候補', f'{relative}:{number}', pattern)
for error in errors:
    print('要修正', error, file=sys.stderr)
sys.exit(1 if errors else 0)
