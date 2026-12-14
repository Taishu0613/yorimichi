"""自治体コードの変更は履歴移行のレビューを経てから基準を更新する。"""
import csv
import json
import re
from pathlib import Path

HEADER = ["行政区域コード", "都道府県名\n（漢字）", "市区町村名\n（漢字）",
          "都道府県名\n（ｶﾅ）", "市区町村名\n（ｶﾅ）", "都道府県真偽値",
          "都道府県コード", "豆知識(歴史)", "豆知識(有名なもの)", "みどころ(JSON)"]


def validate(rows, expected):
    if not rows or [s.replace("\r\n", "\n") for s in rows[0]] != HEADER:
        return ["CSVヘッダーの列名または順序が異なります"]
    errors = []
    codes = set()
    prefectures = {r[6]: r[1] for r in rows[1:] if len(r) == 10 and r[5] == 'TRUE'}
    for index, row in enumerate(rows[1:], 2):
        label = f"CSVレコード {index}"
        if len(row) != 10:
            errors.append(label + " 列数")
            continue
        code, name, town, _, _, flag, prefix, _, _, raw = row
        if not re.fullmatch('[0-9]{5}', code) or code in codes:
            errors.append(label + " コード形式または重複")
        codes.add(code)
        is_prefecture = code.endswith('000')
        if (prefix != code[:2] or not name or prefectures.get(prefix) != name
                or flag != ('TRUE' if is_prefecture else 'FALSE') or bool(town.strip()) == is_prefecture):
            errors.append(label + " 自治体と都道府県の対応")
        if raw:
            try:
                spots = json.loads(raw)
            except json.JSONDecodeError:
                spots = None
            if not isinstance(spots, list) or not all(
                isinstance(s, dict) and all(isinstance(s.get(k), str) for k in ('name','category','action','reason'))
                for s in spots
            ):
                errors.append(label + " みどころJSON")
    for title, diff in [('削除', expected - codes), ('追加', codes - expected)]:
        if diff:
            errors.append(f'{title}コード {len(diff)}件 {sorted(diff)[:10]}')
    return errors


def check(path):
    expected = set(Path(__file__).with_name('codes.txt').read_text().splitlines())
    with path.open(encoding='utf-8-sig', newline='') as f:
        rows = list(csv.reader(f, strict=True))
    print("マスタ件数", len(rows) - 1)
    return validate(rows, expected)
