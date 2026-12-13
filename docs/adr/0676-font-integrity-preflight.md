# ADR 0676: プリフライトでフォントのテーブル、埋め込んだ字と配置を照合する

Status: accepted-pending

## 文脈

文字の送りが合わなければ、組版時に収まった外字が印刷で隣の字に重なる。
PDF にフォントがあっても、サブセットの対応が壊れると表示する字やコピーした文字列が変わる。

## 調査した事項

[現在の検査](../../modules/golem-preflight/src/Golem/Preflight.hs) は欠字を G09002、埋め込みの欠落を G09019 で報告する。
[PDF/X-4 の描画の検査](../../modules/golem-pdf/src/Golem/Pdf/X4/Draw.hs) は Identity-H と Identity-V で GID 0 への対応や CIDToGIDMap の範囲外を調べる。
[PDF の書き出し](../../modules/golem-pdf/src/Golem/Pdf/Writer.hs) は ToUnicode を生成する。
これらの処理だけでは、最終バイト列から取り出した字形と文字列、配置が原稿と組版の結果に一致するかを判定できない。

## 実装すること

### 検査の入力と報告

`golem preflight` に三つの独立した規則を加える。
[現在の規則](../specifications.md#golem-preflight) と同じく preflight.toml の各節の level で変更できるようにする。

| 節 | コード | basic と screen | print | none |
| --- | --- | --- | --- | --- |
| font-tables | G09112 | warning | error | off |
| font-subset | G09113 | warning | error | off |
| font-metrics | G09114 | warning | error | off |

有効な規則に必要な情報だけを集め、フォントの実体は内容の SHA-256、フェイス番号と可変軸の値で区別する。
golem-driver はサブセット化前の字形、文字列、原稿範囲と配置の記録を、最終 PDF のバイト列とともに検査に渡す。
検査は同じ入力を読み、システムフォントを探さず、外部コマンドも実行しない。

違反を verification の violation、必要な資料がなく判定できない場合を unchecked とし、どちらも規則の重大度で報告する。
有効な error が一件でもあれば終了コードを非ゼロにする。
出力前に処理が止まったら既存の原因の diagnostic を保ち、実行できなかった規則は skipped-checks と skipped-reasons に載せる。
埋め込み自体の欠落は [root ADR 0232](0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md) の G09019 に任せる。
PDF/X-4 検査の判定は変えない。

facts には規則、段階、理由、フォント名、該当するテーブル、PDF オブジェクト、ページ、文字コード、CID、GID、期待値と実測値のうち得られた値を載せる。
同じ規則、実体、箇所と原因をまとめ、ページを昇順にし、規則、実体、先頭ページ、原稿位置、原因の順で返す。
diagnostic 一覧、設定のスキーマ、補完、印刷所別プリセットの検査表にも追加する。

### 入力と埋め込みのテーブル

G09112 は選んだフェイスのディレクトリでタグの重複、範囲、重なりとチェックサムを検査する。
コレクションのフェイス間で共有する表を重複としない。
head の checkSumAdjustment をゼロとして表のチェックサムを求める。

元の sfnt では head、maxp、cmap、hhea、hmtx を読み、unitsPerEm、グリフ数、マッピング先、長いメトリクスの個数と残るサイドベアリングの長さを突き合わせる。
縦の表があれば vhea と vmtx も対で照合する。

TrueType の輪郭では loca の形式、項目数、単調性、glyf の末尾、複合グリフの参照範囲と循環を検査する。
CFF では CharStrings の個数とインデックス、CID キーの場合は charset、FDSelect と FDArray の参照を確認する。
ビットマップだけの入力に glyf を要求しない。

### アルゴリズム（実際に描く字と抽出する文字列）

G09113 は出力を読み直し、ページと参照先の Form XObject で文字を描く命令からフォントと使用コードを集める。
参照の循環や未対応の符号化は未検査にする。
FontFile2 の TrueType サブセットでは head、hhea、hmtx、maxp、loca、glyf を要求し、G09112 と同じ構造を検査する。
埋め込みに限った欠落や不整合は G09113 にまとめる。
FontFile3 の CIDFontType0C は裸の CFF として検査し、sfnt の表を要求しない。

使用コードを Encoding で CID に変換し、TrueType は CIDToGIDMap のストリームまたは Identity、CID キーの CFF は charset を引いて実在するグリフまで追う。
元の GID をそのまま期待せず、サブセット化で決めた対応と照合し、欠落、誤った割り当て、欠けた部品を報告する。
元からの欠字には G09002 を使う。

Golem が生成する Type0 フォントには ToUnicode を要求し、文字コードから直接引く。
不正な UTF-16BE、矛盾する重複、必要な対応の欠落を報告する。
合字、異体字セレクターと補助平面の文字はスカラー列で比較する。
ActualText が一つのクラスタを代表するときはその範囲を一度だけ復元し、個々のグリフに同じ文字列を要求しない。
画像としてのみ描く字にはテキスト命令の対応を要求しない。

### 合成フォントと外字の寸法

G09114 は合成前の構成フォントと外字の指定から、倍率、基線移動、縦横の原点と送りを反映した期待値を求める。
合成時には構成元のハッシュ、元の GID、出力先の GID、変換と丸め後の寸法を記録し、出力フォントのハッシュで関連付ける。
既製の外字には同じ欄を持つ期待値を指定できるようにする。
合成または外字と指定された対象に根拠がなければ、合成前との比較だけを未検査とする。

選択した字形の寸法、組版結果、PDF の W と DW、縦の W2 と DW2、文字行列と位置調整を順に照合する。
字詰め、カーニング、縦中横と意図した基線移動は配置に反映し、フォント本来の送りと分ける。
[PDF の寸法の規則](../golem-pdf/specifications.md#フォントの埋め込み) に従い、有理数で換算して各出力段階の丸め後に比較する。
縦の表がないときは同じ既定の原点を使い、量子化後に一単位でも違えば報告する。

## 実装しないこと

フォントを修復せず、見た目の好みや未知の外字の意図を推測しない。
ToUnicode の要件をあらゆる PDF/X-4 の適合条件とはしない。

## 型とデータ構造

同じフォントの異なるインスタンスを区別して検査する。
疑似コードの `?` は省略可能な値を表す。

```text
Face = {sha256: Hex64, index: Nat, axes: Map<Text, Rational>}
Metrics = {advance: Rational, origin: (Rational, Rational), baseline: Rational}
Expected = {face: Face, gid: Nat, subsetGid: Nat, text: Text, source: Span, metrics: Metrics}
Finding = {code: G09112 | G09113 | G09114, verification: violation | unchecked,
           face: Face?, stage: Text, reason: Text, table: Text?, object: Nat?,
           pages: List<Nat>, charCode: Bytes?, cid: Nat?, gid: Nat?,
           expected: Text?, actual: Text?}
```

## 不変条件

- I1: 使用コードから得た字と復元文字列のどちらかが異なれば両方を合格とはしない。
- I2: 意図した変換を含む期待値と一致する配置をずれとしない。
- I3: 検査の有無で PDF のバイト列は変わらず、同じ入力で diagnostic の順序は変わらない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 違う有効な GID を割り当てる | G09113 | I1 |
| ToUnicode のみ別の字 | G09113 | I1 |
| 合成時の基線移動を二度適用 | G09114 | I2 |
| 正しい縦の既定値 | ずれなし | I2 |
| 同じフォントを二ページで使用 | ページを昇順に集約 | I3 |

## 受けいれ条件

- A1: print で三種類の異常を別々に検出し、JSON から該当する字か表を特定できる。
- A2: 正しい縦横の見本を通し、未検査と違反を区別できる。

## テスト設計

`root_adr0676_i1_subset` は正常な PDF から CID 対応、ToUnicode、必須表、複合部品を一つずつ壊し、ストリーム長と相互参照を直して検査する。
`root_adr0676_i2_metrics` は合成フォントと外字を縦横で組み、倍率、基線、送りと原点を別々に一単位変える。
`root_adr0676_i3_bytes` は全規則の有効時と無効時の PDF、並列度を変えたときの diagnostic JSON をそれぞれバイトで比べる。
`root_adr0676_a1_tables` は入力の loca の逆転、hmtx の切断と CFF の不正な参照についてコード、表名と終了値を確かめる。
`root_adr0676_a2_cases` は正常な合字、異体字、ActualText、裸の CFF、根拠のない外字と出力前の失敗を区別する。
メンテナーは同じ見本で Acrobat Pro のプリフライト、表示とコピーを確認し、検出範囲の違いを記録する。

## トレードオフ

最終 PDF を読み直す時間と合成元の記録を保つ手間が増える。
書き出しの途中で生じた誤りと、元のフォントにある問題を分けて報告できる。

## 参考文献

- `golem-pdf ADR 0019`（ローカルの `13acde283`、`docs/golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md`）
