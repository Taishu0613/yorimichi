"""旅行モードの都道府県アイコンを国土数値情報 N03 から作る。出典と加工内容は BoundaryData/generated/BoundaryData/attribution.txt 参照。"""
import argparse
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'BoundaryData/generated/BoundaryData/prefectures/lod1_500m'
TARGET = ROOT / 'WAGhack/TravelWidget/Shapes.xcassets'


def area(points):
    return abs(sum(x * v - u * y for (x, y), (u, v) in zip(points, points[1:]))) / 2


def bounds(points):
    xs, ys = zip(*points)
    return min(xs), min(ys), max(xs), max(ys)


def silhouette(geometry):
    polygons = geometry['coordinates']
    if geometry['type'] == 'Polygon':
        polygons = [polygons]
    # 図鑑と同じく本土を基準にする。佐渡・淡路などの大きな島を残し、
    # 小笠原や先島諸島まで縮小して本土が点になってしまうのを避ける。
    mainland = max(polygons, key=lambda polygon: area(polygon[0]))
    _, south, _, north = bounds(mainland[0])
    correction = math.cos(math.radians((south + north) / 2))

    def project(ring):
        return [(x * correction, -y) for x, y in ring]

    left, top, right, bottom = bounds(project(mainland[0]))
    extent = max(right - left, bottom - top)
    padding = extent * 0.18
    paths = []
    for polygon in polygons:
        exterior = project(polygon[0])
        x0, y0, x1, y1 = bounds(exterior)
        if max(x1 - x0, y1 - y0) < extent * 0.06:
            continue
        if min(x0 - left, y0 - top, right - x1, bottom - y1) < -padding:
            continue
        paths.append(exterior)
        for hole in polygon[1:]:
            ring = project(hole)
            if area(ring) >= extent * extent * 0.001:
                paths.append(ring)

    left, top, right, bottom = bounds(point for ring in paths for point in ring)
    scale = 94 / max(right - left, bottom - top)
    center_x, center_y = (left + right) / 2, (top + bottom) / 2
    def position(point):
        x, y = point
        return 50 + (x * correction - center_x) * scale, 50 + (-y - center_y) * scale

    segments = []
    for ring in paths:
        points = [f'{50 + (x - center_x) * scale:.1f},{50 + (y - center_y) * scale:.1f}'
                  for x, y in ring]
        segments.append('M' + ' '.join(points) + 'Z')
    svg = ('<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">'
            f'<path fill-rule="evenodd" d="{"".join(segments)}"/></svg>\n')


    return svg, position, paths, correction


def inside(point, ring):
    x, y = point
    crossings = 0
    for (a, b), (c, d) in zip(ring, ring[1:]):
        if (b > y) != (d > y) and a + (y - b) * (c - a) / (d - b) > x:
            crossings += 1
    return crossings % 2 == 1


def interior(polygon):
    # 細長い区・入り江・穴のある市でも印が陸地に載るよう、最も幅のある断面を使う。
    _, low, _, high = bounds(polygon[0])
    width = 0
    for index in range(1, 10):
        y = low + (high - low) * index / 10
        xs = sorted(a + (y - b) * (c - a) / (d - b)
                    for ring in polygon for (a, b), (c, d) in zip(ring, ring[1:])
                    if (b > y) != (d > y))
        for left, right in zip(xs[::2], xs[1::2]):
            if right - left > width:
                width = right - left
                point = ((left + right) / 2, y)
    if width == 0:
        raise ValueError('行政区域の内点を確定できません')
    return point


def highlights(source, code, position, paths, correction):
    # 県画像から省いた島を本土の別の場所に載せず、独立の小窓に描く。
    def visible(point):
        x, y = point
        return sum(inside((x * correction, -y), path) for path in paths) % 2 == 1

    result = {}
    for feature in json.loads(source.read_text())['features']:
        key = feature['properties']['c']
        if key == code + '000':
            continue  # 所属未定地
        if key in result or len(key) != 5 or not key.startswith(code):
            raise ValueError(key)
        geometry = feature['geometry']
        pieces = geometry['coordinates']
        if geometry['type'] == 'Polygon':
            pieces = [pieces]
        main = max(pieces, key=lambda polygon: area(polygon[0]))
        marker = interior(main)
        inset = not visible(marker)
        if inset:
            _, project, _, _ = silhouette({'type': 'Polygon', 'coordinates': main})
            pieces = [main]
        else:
            project = position

        # 100ptの枠を0.1pt単位で整数化。小さな付属島は省く。
        rings = []
        for piece in pieces:
            if piece is not main:
                if area(piece[0]) < area(main[0]) * 0.01 or not visible(interior(piece)):
                    continue
            for ring in piece:
                points = []
                for point in ring[:-1]:
                    x, y = project(point)
                    pair = [round(x * 10), round(y * 10)]
                    if points[-2:] != pair:
                        points.extend(pair)
                if len(points) >= 6:
                    rings.append(points)
        if not rings:
            raise ValueError(key)
        result[key] = dict(inset=inset, marker=[round(v * 10) for v in project(marker)], rings=rings)
    return json.dumps(result, separators=(',', ':'), sort_keys=True) + '\n'


def generate(source, target, check):
    def emit(path, content):
        if check:
            if not path.exists() or path.read_text() != content:
                raise SystemExit(f'再生成してください: {path}')
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)

    info = {'info': {'author': 'xcode', 'version': 1}}
    emit(target / 'Contents.json', json.dumps(info, indent=2) + '\n')
    for number in range(1, 48):
        code = f'{number:02d}'
        feature, = json.loads((source / f'prefecture_{code}_lod1.geojson').read_text())['features']
        if feature['properties']['p'] != code:
            raise ValueError(code)
        folder = target / f'TravelShape{code}.imageset'
        name = f'TravelShape{code}.svg'
        catalog = dict(info, images=[{'filename': name, 'idiom': 'universal'}],
                       properties={'template-rendering-intent': 'template', 'preserves-vector-representation': True})
        svg, position, paths, correction = silhouette(feature['geometry'])
        emit(folder / name, svg)
        towns = source.parents[1] / 'municipalities' / source.name / f'municipality_{code}_lod1.geojson'
        emit(target.parent / 'Highlights' / f'TravelHighlight{code}.json',
             highlights(towns, code, position, paths, correction))
        emit(folder / 'Contents.json', json.dumps(catalog, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    generate(DATA, TARGET, parser.parse_args().check)
