# 検証
リポジトリ直下で実行。Python 3.9以上と、アプリテストにはXcodeとiOS 26.5ランタイムを使う。

- `python3 scripts/audit.py` は資料の参照・CSV・ソース有無を検査する。行数、全件取得の可能性、分離タスク、同期読み込みは文字列検索による候補。候補だけでは失敗しない。
- `python3 scripts/audit.py --local` はさらに [境界データ](../BoundaryData/README.md) の各ファイルを確認する。クローン直後には生成か既存生成物の配置が必要。
- `scripts/test.sh WAGhackTests/MapVisitRecorderTests` で絞り込み、`scripts/test.sh` で単体テスト全体を実行する。専用端末と一時ビルドを終了時に削除し、表示したパスにログを残す。ランタイムと機種は RUNTIME、DEVICE_TYPE で指定できる。
- UIテスト、実機での位置情報・課金確認、動画性能計測は別途行う。条件付きテストのスキップ数もログで確認する。

GitHub Actions の Yorimichi quality は main 向けPRと手動実行で、Linux上の監査・シェル構文・異常系テスト・規模の変化を確認する。Pagesの公開処理は行わない。iOSビルドは地図生成物を持つMacで実行する。

## 変更の影響と基準値
- `python3 -B -m unittest discover -s scripts/quality` で監査自体の異常系を確認する。行政区域コード変更時は scripts/quality/codes.txt の追加・削除、旧記録の移行、期待件数、同期版を一緒にレビューする。監査を通す目的で基準を自動更新しない。
- `python3 scripts/quality_report.py --impact Municipality --baseline scripts/quality/baseline.json` は型名に一致する参照候補、行数、巨大ファイル、分離タスクとテスト宣言数の差を表示する。文字列検索なので動的参照や別名は追えない。候補だけで削除しない。
- クリーンビルドの `--log /path/to/test.log` を渡すと、本体の警告とテスト結果を集計する。差分ビルドで警告ゼロでも全体の解消とは断定しない。
- [リリース手順と中断記録](RELEASE.md)

地図の表示状態と写真の取り違えは MapPresentationStateTests と FirstVisitImagesTests で検証する。保存速度の大幅な悪化は、ビルドを止めてから Mac で [訪問保存の性能確認](../scripts/visit_benchmark/README.md) を実行して調べる。

## 地図境界
BoundaryRenderingTests は遠距離移動、メモリ警告、再要求、表示切替と明暗の色解決を確認する。MapKit は描画時にメインスレッド外から色を参照する。Swift 6 のメインアクター分離違反を防ぐため、動的な色のクロージャには @Sendable を付ける。実機比較は [計測記録](PERFORMANCE.md) を参照。

## 未訪問通知
境界を更新したら python3 scripts/alert_index.py で AlertBounds.bin を再生成し、python3 scripts/alert_index.py --check で検査する。AlertBoundaryLookupTests は同梱地図を使う。AlertCheckPolicyTests は高速時の間引きと再判定期限を確認する。バックグラウンドの検証では実際の通知、圏外、移動後の自動保存・手動保存の競合、端末の発熱と消費電力も確認する。
