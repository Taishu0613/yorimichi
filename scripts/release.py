#!/usr/bin/env python3
"""ローカルのテストと配布用アーカイブをひとまとめに記録する。アップロードは行わない。"""
import argparse
import datetime
import hashlib
import json
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def archive_metadata(archive):
    info = plistlib.loads((archive/'Info.plist').read_bytes())['ApplicationProperties']
    app = archive/'Products'/info['ApplicationPath']
    settings = plistlib.loads((app/'Info.plist').read_bytes())
    if settings['CFBundleIdentifier'] != 'com.wakasugi.yorimichi':
        raise ValueError('別アプリのアーカイブです')
    return dict(version=settings['CFBundleShortVersionString'], build=settings['CFBundleVersion'],
                xcode=settings['DTXcodeBuild'], sdk=settings['DTSDKName'],
                csv=digest(app/'LocalGovernmentCodeJapan_Knowledge.csv'),
                boundary_revision=json.loads((app/'manifest.json').read_text())['buildRevision'],
                manifest=digest(app/'manifest.json'))


def snapshot():
    return dict(commit=output('git','rev-parse','HEAD'),
                branch=output('git','rev-parse','--abbrev-ref','HEAD'),
                dirty=bool(output('git','status','--porcelain')),
                csv=digest(ROOT/'LocalGovernmentCodeJapan_Knowledge.csv'),
                manifest=digest(ROOT/'BoundaryData/generated/BoundaryData/manifest.json'))


def save(path, record):
    record['updated_utc'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    tmp = path.with_suffix('.tmp')
    tmp.write_text(json.dumps(record, ensure_ascii=False, indent=2)+'\n')
    os.replace(tmp, path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--archive', action='store_true', help='テスト後にローカルアーカイブを作る')
    parser.add_argument('--inspect', type=Path, help='既存アーカイブの実際の内容だけ表示')
    args = parser.parse_args()
    if args.inspect:
        print(json.dumps(archive_metadata(args.inspect), indent=2))
        return
    source = snapshot()
    print(json.dumps(source, indent=2))
    if not args.archive:
        return
    if source['dirty']:
        parser.error('未コミットの差分があるのでアーカイブを中止しました')
    parent = Path.home()/'Library/Developer/Xcode/Archives'
    parent.mkdir(parents=True,exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='Yorimichi-', dir=parent))
    archive = work/'WAGhack.xcarchive'
    path = work/'release.json'
    record = dict(source=source, stage='testing', tests='unconfirmed', submitted_at=None)
    print(path, flush=True)
    save(path, record)
    subprocess.run(['scripts/test.sh'], cwd=ROOT, check=True)
    record.update(stage='archiving', tests='passed')
    save(path, record)
    subprocess.run(['xcodebuild','archive','-project','WAGhack/WAGhack.xcodeproj','-scheme','WAGhack',
                    '-configuration','Release','-destination','generic/platform=iOS','-archivePath',str(archive)],
                   cwd=ROOT,check=True)
    actual = archive_metadata(archive)
    if snapshot() != source or any(actual[key] != source[key] for key in ['csv','manifest']):
        raise ValueError('作成中のソース変更または生成物の不一致を検出しました')
    record.update(stage='archived', artifact=actual)
    save(path, record)
    print(path)


if __name__ == '__main__':
    main()
