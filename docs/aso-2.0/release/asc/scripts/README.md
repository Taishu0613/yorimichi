# 2.0の下書きを入れ直すスクリプト

2026-12-28に作った2.0の版(1.8.5を先に出すため削除)を、新しく作った2.0の版に入れ直すためのもの。
`~/AI/scripts/ios-release/asc.py` と `screenshots.py` を使う。認証は環境変数 `ASC_KEY_ID` / `ASC_ISSUER_ID` / `ASC_KEY_PATH`
(値はここに書かない)と `PYTHONPATH=~/AI/scripts/ios-release`。

1. 版を作る(releaseType MANUAL): `python3 create_version.py 2.0`(版IDを表示)
2. 文章と審査メモ: `python3 restore_texts.py <版ID>`(`../ja_*.txt` `../en_*.txt` `../review_notes.txt`。キーワード・URLは引き継ぎのまま触らない)
3. jaのスクショ: `python3 shots_ja.py <版ID> APP_IPHONE_67 ../../../screenshots/iphone/*.png` など(iPad=APP_IPAD_PRO_3GEN_129、Watch=APP_WATCH_SERIES_10)
4. jaの動画: `python3 previews_ja.py <版ID>`(ポスター 00:00:01:27)

ヘッダー・検索結果用の画像は、版を作ると前の版から引き継がれる(`version_2.0.json` の placements で確かめる)。
