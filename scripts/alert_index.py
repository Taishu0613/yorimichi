"""通知用の行索引を作る。境界データ再生成後に実行する。"""
import argparse
import hashlib
import json
import math
from pathlib import Path
import struct

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'BoundaryData/generated/BoundaryData'
TARGET = ROOT / 'WAGhack/WAGhack/Features/NewMunicipalityAlert/AlertBounds.bin'


def generate(folder):
    manifest = (folder / 'manifest.json').read_bytes()
    result = bytearray(hashlib.sha256(manifest).digest())
    codes = set()
    files = [f for f in json.loads(manifest)['files']
             if f['layer'] == 'municipalities' and f['lod'] == 4]
    if len(files) != 47:
        raise ValueError('47都道府県分の境界が必要です')
    for entry in sorted(files, key=lambda f: f['path']):
        data = (folder / entry['path']).read_bytes()
        if hashlib.sha256(data).hexdigest() != entry['sha256']:
            raise ValueError(entry['path'])
        offset = count = 0
        for line in data.splitlines(keepends=True):
            start = offset
            offset += len(line)
            if not line.startswith(b'{"type":"Feature"'):
                continue
            raw = line.rstrip(b',\r\n')
            feature = json.loads(raw)
            code = feature['properties']['c']
            if code in codes or entry['path'] != f'municipalities/lod4_20m/municipality_{code[:2]}_lod4.geojson':
                raise ValueError(code)
            codes.add(code)
            count += 1
            geometry = feature['geometry']
            polygons = geometry['coordinates']
            if geometry['type'] == 'Polygon':
                polygons = [polygons]
            xs, ys = zip(*(pt for polygon in polygons for ring in polygon for pt in ring))
            result.extend(struct.pack('<4i3I', math.floor(min(xs)*1e6), math.floor(min(ys)*1e6),
                                      math.ceil(max(xs)*1e6), math.ceil(max(ys)*1e6),
                                      int(code), start, len(raw)))
        if count != entry['featureCount']:
            raise ValueError(entry['path'])
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    if parser.parse_args().check:
        if TARGET.read_bytes() != generate(DATA):
            raise SystemExit('python3 scripts/alert_index.py で通知用索引を再生成してください')
    else:
        TARGET.write_bytes(generate(DATA))
