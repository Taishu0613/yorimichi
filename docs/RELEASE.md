# リリースと中断からの再開

## 作業を引き継ぐ
- 着手時は `git status -sb` と `python3 scripts/checkpoint.py` を確認する。記録はworktree固有のGit管理領域にあり、リモートには送らない。
- 区切りで `python3 scripts/checkpoint.py --done "同期処理の変更" --next "回帰テスト"` を実行する。秘密情報、座標、ユーザーの記録は書かない。
- `scripts/test.sh` は実行中・成否と検証対象を記録する。中断時はログを確認し、差分が変わった場合は再検証する。再開記録は使用制限の解除や自動実行を保証しない。

## 配布の準備
1. App Store Connectで使用済みのビルド番号を確認し、本体のDebug・Release設定をそろえる。2026-12-14時点の構成は1.8.3（2）、直近の再提出は1.8.3（3）。次の提出時は未使用の番号を選ぶ。
2. `python3 scripts/release.py` でGitと同梱元の指紋を確認する。配布用ソースがコミット済みであることを確認してから `python3 scripts/release.py --archive` を使う。ローカルテスト後にReleaseをアーカイブし、隣の release.json にコミット、ブランチ、結果、バージョン、ビルド番号、Xcode・SDK、地図版、CSV・マニフェストの指紋を残す。途中で停止した場合は stage を確認する。
3. `python3 scripts/release.py --inspect /path/to/WAGhack.xcarchive` で実物を再確認する。別のソースから作ったアーカイブに現在のHEADを割り当てない。配布時の自動採番を使う場合はアップロード後の番号も照合する。
4. アップロード・審査提出は別操作。提出できたときだけ、App Store Connectの対象ビルドと日時を照合し、release.json の submitted_at にタイムゾーン付きの提出日時を記入する。提出前はnullのままにする。
