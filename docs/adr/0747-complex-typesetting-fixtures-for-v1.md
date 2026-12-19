# ADR 0747: v1.0.0 向けの複雑な組版 fixture を追加する

Status: accepted

## 文脈

[root ADR 0175](0175-complex-typesetting-fixture.md) は、機能のあいだの相互作用を固定するために、縦組み一段の本（`complex-vertical`）と横組み二段の本（`complex-horizontal`）の二冊の fixture を設けた。
しかし、この二冊は v0.1.0-rc4 時点の機能を基準にしており、縦組みの本文の段組み、原稿途中の段数切り替え（`@columns`）、縦組みの非マスターテキストフレーム、閉じたパスのテキストフレーム、マスターページ継承、可変フォントの座標指定といった後続機能の組み合わせを含んでいない。

そのため、v1.0.0 のリリース前に、単体テストでは見落としやすい機能間の相互作用を、golden 検査、決定性検査、見た目の回帰テストの三層で固定する必要がある。
ただし、ページ数が過大な本を足すと CI の `visual` ジョブの実行時間（[root ADR 0095](0095-visual-job-in-ci.md)）を圧迫するため、目的を絞った構成にしなければならない。

## 調査した事項

`origin/main`（`6e772c37e`）で次の事実を確認した。

- `examples/driver/complex-vertical/style.toml` は B6 判、右綴じ、縦組み、1 段（`columns = 1`）、`G07030` と `G07046` を `silence-notices` に指定している（`manifest.toml`）。
- `examples/driver/complex-horizontal/style.toml` は A5 判、左綴じ、横組み、2 段（`columns = 2`）、同じく `G07030` と `G07046` を `silence-notices` に指定している。
- 段間の罫線は [docs/adr/0018](0018-multi-column-layout.md) の「実装しないこと」に含まれており、現在の実装にない。
- 二段以上の段組みで図版の回り込み（`wrap`）を使うと、エラー `G07026` になる（`modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs:321`、`docs/specifications.md`）。一段の `@columns` 区間では使える。
- 章単位の本文の書字方向（`[page]` の `writing-mode`）の切り替えは実装されておらず、`writing-mode` を持てるのは非マスターのテキストフレームだけである（`docs/specifications.md`）。章単位の段数切り替えは `@columns` と `[column-sets.*]`（[root ADR 0717](0717-switch-the-column-layout-in-the-manuscript.md)）で可能である。
- フォント役割の `instance` と `axes` は、その役割の `ja` と `latin` の両方の面に適用されるため（`modules/golem-driver/test/FontInstanceSpec.hs:114-122`）、リポジトリ内の静的フォント `NotoSerifJP-Regular.otf` を持つ役割に指定すると `G08110`/`G08111` になる。欧文専用の役割に TrueType 可変フォント `samples/tempest/fonts/SourceSerifVariable-Roman.ttf` を指定すれば動作する。
- `scripts/visual/build.sh`（30〜35 行目）は、`complex-vertical` と `complex-horizontal` を視覚回帰の入力として登録している。
- `examples/driver/specimens/` には `frames`、`frame-writing-modes`、`gutter-frames`、`outlines` などの個別見本があるが、章構成、脚注、索引、参考文献、複数出力形式と組み合わせた本単位の fixture はない。
- `scripts/determinism/hashes.txt` は、`golem` 出力のバイト列ハッシュを固定している。
- [root ADR 0233](0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md) は、人の判断を要する見た目の受け入れを参照作成時に一度行い、幾何の性質は構造テストで検証し、変わらないことはハッシュで守るという役割分担を定めている。

## 実装すること

### 1. 追加する二冊の fixture

`examples/driver/` に次の二冊の fixture を追加し、既存の二冊で覆えていない機能組み合わせを分担させる。

| fixture 名 | 判型、綴じ、書字方向 | 主に組み合わせる機能 | 目安ページ数 |
| --- | --- | --- | --- |
| `complex-vertical-multicol` | A5、右綴じ、縦組み二段（一部 `@columns` 一段、索引は三段） | 縦組み多段の本文、段ごとの脚注と区切り罫、縦中横、ルビ、圏点、縦組みダッシュ、段幅適合の図版、一段の `@columns` 区間での図版の回り込み、柱とノンブル、欧文専用の可変フォント役割（`instance`/`axes`）とインライン `[font-axes]` | 12〜24 ページ |
| `complex-mixed-direction` | A5、左綴じ、横組み基調（章で段数切替＋縦組みフレーム） | `@columns` と `[column-sets.*]`（[root ADR 0717](0717-switch-the-column-layout-in-the-manuscript.md)）による横組み一段と横組み二段の章単位切替、縦組みの非マスターテキストフレーム（`@frame` とマスターページの `frames`、[root ADR 0490](0490-test-the-writing-mode-of-a-frame.md)）の併用、切替境界の柱とノンブル連続性、マスターページ継承（`based-on` と `@master`、[root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)）、閉じたパスのテキストフレーム（[root ADR 0437](0437-paths-and-the-box-model.md)、[root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)）、表と脚注、参考文献、多言語混植、`ot-features` | 16〜28 ページ |

各 fixture の出力形式、フォント配置、および抑制する notice は次の規則に従う。
`manifest.toml` は `pdf`、`html`、`epub`、`text` の四ターゲットを有効にし、`silence-notices` はその fixture が意図的に検証する notice コードだけをコメント付きで列挙して未知や予期しない diagnostic をゼロにする。
フォントはリポジトリ内の既存配布フォント（`NotoSerifJP-Regular.otf`、`SourceSansPro-Regular.otf`、および `complex-vertical-multicol` 用の TrueType 可変フォント `SourceSerifVariable-Roman.ttf`）を `examples/prepare.sh`（および `scripts/visual/build.sh`、`scripts/determinism.sh`）で配置して重複コミットを避け、CFF2 フォントの組版ケースは CFF2 可変フォント埋め込みの提案が採択され実装されるまで含めない。

### 2. 三層の検証（golden、決定性、視覚回帰）

追加する二冊を次の三つの検査へ登録する。

1. **golden と幾何構造テスト（`golem-driver`）**: 既存 `OutputGoldenSpec` および [root ADR 0233](0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md) の方式に従い、予期しない diagnostic が 0 件であること、章切替後の段数（`@columns`）が期待値であり縦組みフレームが縦組みで組まれること、脚注が該当段の矩形内に収まること、テキスト抽出に欠落や順序逆転がないことを構造テストで検証する。
   ページ数は [root ADR 0220](0220-page-count-range-of-complex-fixtures.md) と同じ方式で許容範囲を設定する。
2. **決定性検査（`scripts/determinism.sh`、`scripts/determinism/hashes.txt`）**: 四ターゲット（`pdf`、`html`、`epub`、`text`）を二回ビルドしてバイト列が一致することを確認し、固定ハッシュを登録する。
   EPUB は [root ADR 0361](0361-epub-byte-determinism.md) と [root ADR 0421](0421-epub-determinism-per-version-and-fonts-outside-the-project.md) の条件に従う。
3. **視覚回帰テスト（`scripts/visual/build.sh`、`scripts/visual/test.sh`、`VisualSubsetSpec.hs`）**: `list()` に `complex-vertical-multicol` と `complex-mixed-direction` を追加し、`scripts/visual/check.sh --accept` で 72 dpi ページの SHA-256 参照を作成する。
   CI の `visual` ジョブの増分時間が [root ADR 0095](0095-visual-job-in-ci.md) の目安（2 分）を大きく超えないよう、ページ数を上の目安範囲内に抑える。

## 実装しないこと

- 既存の `complex-vertical` と `complex-horizontal` の内容や参照ハッシュを変更すること。
- 段間の罫線や章単位の本文の書字方向切替を新規に実装すること（本 ADR は既存機能の組み合わせの固定に絞る）。
- 二段以上の段組みで図版の回り込み（`wrap`）を使うこと（`G07026` の仕様を変えない）。
- 数式と TikZ を含むサンプル本三冊（`docs/roadmap.md` の該当項目）をこの ADR に含めること。
- InDesign などの外部ツール出力を CI の参照画像にすること。
- CFF2 可変フォントを、その埋め込み対応の採択と実装の完了前に組み込むこと。

## 不変条件

- I1: 二冊の fixture は、`pdf`、`html`、`epub`、`text` の四ターゲットすべてで `silence-notices` に列挙したもの以外の diagnostic を出さずにビルドできる。
- I2: 同じ入力から各 fixture を二回ビルドすると、四ターゲットすべての出力バイト列が一致する。
- I3: `complex-vertical-multicol` の脚注矩形は注の印が置かれた段の矩形の下端側に収まり、段間を越えて隣段に重ならない。
- I4: `complex-mixed-direction` で `@columns` により段数を切り替えた章の先頭ページから末尾ページまで、ページ番号が欠番と重複なく単調増加し、切替後の段数が `[column-sets.*]` の定義と一致する。あわせて縦組みテキストフレームは縦組みで配置される。
- I5: 既存の `complex-vertical` と `complex-horizontal` の参照ハッシュと出力バイト列は変わらない。
- I6: 視覚回帰テストの入力一覧（`scripts/visual/build.sh --list`）と参照ハッシュファイルの集合が一致する。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `complex-vertical-multicol` の四ターゲットビルド | エラーおよび未許可 notice が 0 件で、ページ数が 12〜24 の範囲に入る | I1 |
| `complex-mixed-direction` の章切替境界（横二段から縦組みフレーム併用の横一段、横一段から横二段） | 切替直後の章が新しい段数で組まれ、縦組みフレームが縦組みになり、ノンブルが連続する | I1, I4 |
| `complex-vertical-multicol` の段組み内脚注 | 脚注矩形が該当段の幅に収まる | I3 |
| 二冊それぞれを二回ビルドしてハッシュ比較 | 四ターゲットすべてで SHA-256 が一致する | I2 |
| `scripts/visual/test.sh` の実行 | 追加二冊を含め入力一覧と参照が一致する | I6 |
| 既存二冊の決定性検査 | ハッシュが変更前と一致する | I5 |

## 受けいれ条件

- A1: 追加した二冊の PDF の視覚回帰参照が CI の `visual` で検証され、72 dpi 参照ハッシュが `scripts/visual/pages/` にコミットされている。目視確認が残る場合は `docs/roadmap.md` に記録する。
- A2: `scripts/visual/check.sh` の実行時間が、[root ADR 0095](0095-visual-job-in-ci.md) の目安を損なわない範囲であることを実装 PR に記録する。

## テスト設計

テスト名は `root ADR 0747` と各番号で始める。

- `golem-driver`: `root ADR 0747 I1, I3, I4` として、二冊のビルド成功、diagnostic がゼロであることの確認、段組み脚注の段内配置、章境界のノンブル連続性と段数の切替、縦組みフレームの向き、テキスト抽出の順序を検証する。
- `scripts/determinism.sh`（および関連テスト）: `root ADR 0747 I2, I5` として、四ターゲットの再現一致と既存二冊の不変を検査する。
- `scripts/visual/test.sh`: `root ADR 0747 I6` として、登録と参照の整合を検査する。
- `root ADR 0747 A1, A2`: 実装 PR 上で `visual` ジョブの通過と `check.sh` の所要時間を計測して記録する。

## トレードオフ

fixture を一冊にまとめる案よりファイル管理対象は増えるが、「縦組み多段」と「段数切替とテキストフレームの併用」という異なる失敗モードを独立に切り分けられる。
また、章単位の本文の書字方向切替や段間罫線を先に実装せず、既存機能の組み合わせに絞ることで、v1.0.0 の前に複雑な相互作用の回帰を先行して固定できる。
各 fixture のページ数を抑えるため、長大な小説やマニュアル規模の改ページ負荷は既存の `pd-*` や `manual` 系の入力で補う。

## 参考文献

- [root ADR 0018](0018-multi-column-layout.md)
- [root ADR 0095](0095-visual-job-in-ci.md)
- [root ADR 0175](0175-complex-typesetting-fixture.md)
- [root ADR 0220](0220-page-count-range-of-complex-fixtures.md)
- [root ADR 0233](0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)
- [root ADR 0361](0361-epub-byte-determinism.md)
- [root ADR 0421](0421-epub-determinism-per-version-and-fonts-outside-the-project.md)
- [root ADR 0437](0437-paths-and-the-box-model.md)
- [root ADR 0438](0438-place-text-frames-anywhere-on-a-page.md)
- [root ADR 0490](0490-test-the-writing-mode-of-a-frame.md)
- [root ADR 0530](0530-master-pages-from-manuscripts-and-based-on-masters.md)
- [root ADR 0717](0717-switch-the-column-layout-in-the-manuscript.md)
- `scripts/visual/build.sh`（30〜35 行目）
- [docs/roadmap.md](../roadmap.md)（107 行目）
