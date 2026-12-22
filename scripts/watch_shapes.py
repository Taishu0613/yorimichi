"""Watchで街の形を拡大するため、N03の50m簡略化境界を市区町村ごとに正規化する。"""
import argparse
import json
from shapes import ROOT, bounds, silhouette


def outline(geometry):
    _, _, paths, _ = silhouette(geometry)
    left, top, right, bottom = bounds(point for ring in paths for point in ring)
    scale = 500 / max(right - left, bottom - top)
    return [[v for x, y in ring[:-1] for v in (round((x - left) * scale), round((y - top) * scale))]
            for ring in paths]


def generate(check):
    base = ROOT / 'BoundaryData/generated/BoundaryData/municipalities/lod3_50m'
    target = ROOT / 'WAGhack/YorimichiWatch/Maps'
    if not check:
        target.mkdir(parents=True, exist_ok=True)
    for i in range(1, 48):
        code = f'{i:02d}'
        source = base / f'municipality_{code}_lod3.geojson'
        towns = {f['properties']['c']: outline(f['geometry'])
                 for f in json.loads(source.read_text())['features'] if f['properties']['c'] != code + '000'}
        markers = ROOT / f'WAGhack/TravelWidget/Highlights/TravelHighlight{code}.json'
        if towns.keys() != json.loads(markers.read_text()).keys():
            raise ValueError(f'{code} 市区町村一覧に差があります')
        output = target / f'WristShape{code}.json'
        data = json.dumps(towns, separators=(',', ':')) + '\n'
        if check:
            if output.read_text() != data:
                raise ValueError(output)
        else:
            output.write_text(data)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    generate(parser.parse_args().check)
