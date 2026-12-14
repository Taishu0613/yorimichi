#!/usr/bin/env python3
"""リポジトリ固有の再開メモ。worktree間で状態を混ぜない。"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]


def git(*args):
    return subprocess.check_output(['git', *args], cwd=root).decode().strip()


def snapshot():
    paths = subprocess.check_output(['git','ls-files','-z','--modified','--others','--exclude-standard'], cwd=root)
    digest = hashlib.sha256(subprocess.check_output(['git','diff','--cached','--binary'], cwd=root))
    for name in sorted(set(paths.split(b'\0')) - {b''}):
        digest.update(name + b'\0')
        path = root/os.fsdecode(name)
        if path.is_symlink():
            digest.update(os.fsencode(os.readlink(path)))
        elif path.is_file():
            digest.update(hashlib.sha256(path.read_bytes()).digest())
        else:
            digest.update(b'missing')
    return dict(commit=git('rev-parse','HEAD'), branch=git('rev-parse','--abbrev-ref','HEAD'),
                diff=digest.hexdigest())


parser = argparse.ArgumentParser()
parser.add_argument('--done')
parser.add_argument('--next')
parser.add_argument('--test')
args = parser.parse_args()
path = Path(git('rev-parse','--absolute-git-dir')) / 'yorimichi-checkpoint.json'
record = json.loads(path.read_text()) if path.exists() else {}
current = snapshot()
if args.done or args.next or args.test:
    if bool(args.done) != bool(args.next):
        parser.error('--done と --next は一緒に指定してください')
    if args.done:
        record.update(done=args.done, next=args.next, source=current)
    if args.test:
        if args.test.endswith('実行中') or 'tested' not in record:
            record['tested'] = current
        record.update(test=args.test)
    record['updated_utc'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
    temp = path.with_suffix('.tmp')
    temp.write_text(json.dumps(record, ensure_ascii=False, indent=2))
    os.replace(temp, path)
print(json.dumps(record, ensure_ascii=False, indent=2))
if record.get('source') and current != record['source']:
    print('記録時から差分が変わりました。再開前に git status と差分を再確認してください。')
if record.get('tested') and current != record['tested']:
    print('前回のテスト時点と一致しません。再検証してください。')
