# Golem のロードマップ

Golem のどのバージョンで何を扱うかを、この文書にまとめる。
今の Golem の振る舞いは [仕様書](specifications.md) に書き、この文書には書かない。
バージョンごとの節に載る項目は、どれも今の Golem にはまだない。
ほかに、実装は終わったが手作業の確かめが残っている項目（手で確かめる項目）、決まっていない事項（未決事項）、扱わないと決めた事項（課題にしなかった事項）もここにまとめる。

どの項目も、着手するときに ADR を作成する。
採択済みの ADR があり、まだ実装していない項目には「（未実装）」と書き、その ADR へリンクする。
実装を終えたら、その項目をこの文書から消し、振る舞いを仕様書に書く。

## リリースの予定

今の計画では、次に v1.0.0 を出す。
これは今の時点の計画であり、変わりうる。
バージョンの付け方は、仕様書の [「バージョン」の節](specifications.md#バージョン) に従う。

## v0.1.0-rc4

v0.1.0-rc4 で扱う項目は、すべて実装した。

## v1.0.0

v1.0.0 の目標には、数式を含む論文を投稿先の雑誌が求める品質で出力できることを含める。
投稿規定に従って書誌と本文中の引用を整えられることも、その条件である。
v1.0.0 のリリースまでに、次の項目を扱う。
仕様や機能を変える項目は、着手するときに ADR を作成する。
節と項目は、上から順に実装できるように並べる。
ほかの項目に依る項目は、その項目より後に置く。

### IR、ABI、レイアウトエンジンの基盤

- **IR と ABI の設計と妥当性の検査**：意味論の IR とプラグインの ABI を設計し、その設計が妥当であることを検査する。どちらも v1.0.0 の後に変えると互換を壊すので、v1.0.0 の前に扱う。検査の方法は、着手するときに ADR で決める。記法、IR、ABI を変えるほかの項目は、この項目の後に扱う。
- **スタイルとレイアウトエンジンの確定と、Emet が出力できるスタイルの形式**：スタイルとレイアウトエンジンの仕様を確定させ、それに合わせて、Emet の関数が出力できるスタイルの形式を決める。`@style` 命令自体も Emet で書く（2026-12-08 のメンテナーの決定）。そのため、`@style` は、v1.x の「基礎の IR と、組み込みの命令の Emet への移行」を待たずに、v1.0.0 で Emet に移す。Emet で書いた組み込みの命令をどの形で Golem に入れるか（未決事項の「組み込みのコマンドを Emet で書き換えること」）も、この項目の ADR で決める。この項目は、IR と ABI の設計の後に扱う。
- **余白などのブロックの命令が重なったときの AST から IR への変換**：`@blank-line`、`@need-lines`、`@page-lines`、`@page-break`、`@column-break`、`@no-page-break` など、余白や改ページを決めるブロックの命令が、ほかのブロックを挟まずに複数並んだときに、AST をどの IR に変換するかを一般の規則として定める。今は `@blank-line` どうしの足し合わせ、`@blank-line` と改ページの組み合わせ（G04010）など、組み合わせごとに個別に決めているだけで（[docs/adr/0046](adr/0046-blank-line-command.md)、[docs/adr/0030](adr/0030-manual-page-break-control.md)）、決めていない組み合わせの変換は定義されていない。段落スタイルの分割禁止と連動（[ADR 0261](adr/0261-keep-options-of-paragraph-styles.md)）は改ページの手での制御と同じ仕組みで組んだ。
- **パス（未実装）**：閉じていないパスの上に文字を置けるようにする。字ごとの位置と回転を有理数で決める方法を ADR で決める。円と星形の閉じたパスのテキストフレームの見本を目で確かめる受けいれ条件 A1 は、「手で確かめる項目」の「閉じたパスのテキストフレームの見本」に移した（[root ADR 0437](adr/0437-paths-and-the-box-model.md)）。
- **一つの長い段落のレイアウトの二乗**：一つの段落の長さに対して、`golem build` と `golem stats` の時間とメモリが二乗に増える処理を調べ、直す。隣り合う地の文を一度に結ぶようにした後も、1024 文字の行を n 行並べた一つの段落で、n=25、50、100 の `golem build` は 2.81s、11.2s、46.0s かかり、最大常駐メモリは 1.27GB、3.46GB、9.9GB に増えた。同じ文字数を 100 の段落に分けると、0.54s、755MB で終わった。二つのコマンドが共有するレイアウトの経路にあると見ているが、位置は特定していない。位置を特定してから ADR で直し方を決め、長い段落の時間とメモリを CI の予算にするかも、そのときに決める（[root ADR 0617](adr/0617-join-neighbouring-texts-in-one-pass.md) の「結合のほかの二乗」と「トレードオフ」）。
- **Emet から WebAssembly への変換**：Emet のコードを WebAssembly（Wasm）にコンパイルできるようにする。Emet ですでに動いている処理を、プラグインのために Rust などで書き直す手間を省くためである。重すぎると分かったら v1.x に移す。着手するときに ADR を作る。
  - 変換には LLVM を使わず、関数型の言語に特化した LLVM のようなコンパイラの基盤を自作する。Emet の関数が純粋関数であることを前提にした最適化をするためである。そのほかの部分は LLVM の手法に倣う。

### テストと CI

- **CI の予算超過の改善**：再利用ワークフローを含めて測ると、プルリクエストの CI の時間は予算 300 秒を超える。[root ADR 0457](adr/0457-split-the-tests-rest-runner-in-two.md) の直後の 20 回の中央値は 864 秒（[訂正した計測](ci-timings/2026-11-27-ci-critical-path-at-execution-revisions.md)）、[root ADR 0481](adr/0481-run-rest-test-suites-one-at-a-time.md) の後の 20 回の中央値は 1914.5 秒だった（[計測](ci-timings/2026-12-01-pull-request-ci-after-adr-0481.md)）。後の 20 回では、最も長い道はすべて文法の証明のジョブを通り、最長の build の脚（tests-rest-b）もすべて 300 秒を超えた。文法の証明を [root ADR 0484](adr/0484-run-the-grammar-proof-only-at-night.md) で夜間に移した後の 20 回の中央値は 556.5 秒で、最も長い道が残った証明を通ったのは 11 回で、tests-rest-b の脚を通ったのは 9 回だった（[計測](ci-timings/2026-12-05-pull-request-ci-after-adr-0484.md)）。tests-rest-b の脚を検査の範囲を保って短くする手段は [root ADR 0536](adr/0536-shorten-the-rest-b-ci-critical-path.md) で扱う。
- **軽量な形式手法の残りの範囲**：規則を不変条件として書き、小さな入力のすべてで確かめる手法を、範囲ごとに一つの ADR と一つのプルリクエストで広げる（[docs/adr/0208](adr/0208-widen-lightweight-formal-methods.md) の 1）。次の範囲では、試作で調べた入力を回帰テストに取り込み、CI で常時調べる範囲を実行時間から決める。
  - **パーサーと `golem fmt` の往復（未実装）**：文法から作る短い原稿を列挙し、`golem fmt` の往復と diagnostics の位置の不変条件で確かめる。[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md) と [root ADR 0354](adr/0354-remove-leading-boms-from-table-files.md) に従い、実際の文法から作った Lean モデルの結果を、パーサーと整形処理の出力に照らして確かめる。
  - **文法のモデルと実装の一般的な対応（未実装）**：子ルールを含む再帰全体、Haskell が返す値、AST、コメントの保存、復旧と診断の位置、整形と評価の往復の一般的な対応を証明し、実装と照合する（[root ADR 0351](adr/0351-prove-parser-formatter-round-trips.md)、[root ADR 0354](adr/0354-remove-leading-boms-from-table-files.md)）。
  - **ページ分割の Lean 検証（未実装）**：[ADR 0352](adr/0352-prove-pagination-in-lean.md) に従い、既存の Alloy モデルの 42 コマンドを Lean の定理または具体例に対応付ける。境界入力でモデルの結果とレイアウトエンジンの出力を照合する。
  - **Alloy のモデルの撤去（未実装）**：ページ分割の Lean 検証を終えた後に、Alloy のモデル（`docs/golem-layout/models/`）、検査のスクリプト、CI のワークフロー、依存と文書の記述を消す。同じ規則を二つの道具で保たないためである（[root ADR 0499](adr/0499-remove-alloy-after-the-lean-proof.md)）。この項目は、ページ分割の Lean 検証の後に扱う。
- **Windows での検査の残り（未実装）**：`windows.yml` は、Windows で golem-cli を組んでテストを走らせ、出力を Linux と照合する（[root ADR 0668](adr/0668-native-windows-ci.md) のうち Golem の部分）。残りは次のとおりで、0668 はこれらと Golem 以外の製品の検査を終えるまで `accepted-pending` のままである。
  - Windows で外している golem-cli のテストを通す（除外のパターンは `windows.yml` の `TASTY_PATTERN` にある）。外した理由は `windows.yml` のコメントにあり、テストがテキストモードで書く入力の CRLF、出力のパスの区切りが `\` になること、GHC に Shift_JIS の符号化が無いこと、名前付き PDF の出力の置き換えが失敗すること（[root ADR 0689](adr/0689-build-multiple-named-pdf-outputs.md) の I2）である。
  - golem-cli のほかのパッケージのテストを Windows で走らせる。
  - `golem.exe` は GHC の MinGW の `libwinpthread-1.dll` に依る。Windows 向けに配布するときは、この DLL を同梱するか、静的にリンクする（配布しないことは「課題にしなかった事項」の「Windows と Intel の CPU の macOS 向けの実行ファイルの配布」にある）。

### 記法と設定の値

- **上書きできない基礎的な命令の用語と基準（未決）**：上書きすると基礎的なことができなくなる命令のほかは上書きできてよい、とメンテナーは決めた（2026-11-26）。どの命令を基礎的とするかの用語と基準を決め、[root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md) の二つの種類を、その基準で決め直す。
- **スタイルの記法の原則**：`style.toml` と原稿でスタイルを書く記法の原則を定める。パスとボックスを前提にする（[root ADR 0437](adr/0437-paths-and-the-box-model.md)）。CSS の悪いところは引きずらない。何を悪いところとするかは、着手するときの ADR で一つずつ挙げて決める。候補は、値の出どころを詳細度とカスケードからしか追えないこと、継承する属性としない属性が混ざること、ボックスの寸法の測り方が二通りあることなどである。スタイルの記法を変えるほかの項目は、この項目の後に扱う。

### diagnostics とビルドの結果

- **一つのコードに一つの原因に合わせたコードの分割**：[Golem ADR 0356](adr/0356-diagnostic-cause-audit.md) の [監査の記録](audits/2026-11-17-diagnostic-cause-audit.md) は、異なる原因を一つにまとめたコードを 62 件挙げ、候補ごとに分け方を提案した。どの提案を採るかを決め、ADR を作成してコードを分ける（仕様書の「設計原則」の「一つのコードに一つの原因」）。コードを分けると、書き手や CI がコードで引いていた扱いが変わるので、1.0.0 の前に済ませる。

### Emet の関数

- **tett23/emet の埋め込み（未実装）**：Golem の Haskell で書いた Emet を、tett23/emet の静的ライブラリの埋め込みに替え、Golem のライブラリを emet のソースの prelude として渡す（[root ADR 0659](adr/0659-embed-tett23-emet.md)）。tett23/emet に前提の P1 から P9 が入ってから実装する。機能の移し先、`golem migrate` の規則、診断のコードの廃止、Haskell の実装を消す時期は、続きの ADR で決める。
- **Emet の評価器のリストのパターンと値の写しの線形の費用**：評価器でリストを `(x : xs)` で分けるパターンは、一度の照合でリストの長さに比例して働くので、このパターンで書いた `List.map` は要素の数の二乗の時間になる。main の 1887b5d5c で、`List.map` を 25,000、50,000、100,000 要素に当てると、ビルドがそれぞれ 2.3 秒、8.9 秒、36.7 秒かかった。また、評価器の値を `Result` に写す `toResult` は、共有した値を参照ごとに別の節に写して共有をほどく。延べの大きさが 2^30 の値を上限 1 億で比べたビルドは、最大の residency が 2.29 GB だった。どちらも新しい ADR で直し、直した後に [root ADR 0612](adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md) の A2 を測り直す。
- **`.gm` に返す値の延べの大きさの上限（未実装）**：Emet の関数が `.gm` に返す値の延べの大きさを、返す時点で手数の上限と比べ、超えたら E04103 とする（[root ADR 0612](adr/0612-bound-the-expanded-size-of-values-emet-returns-to-gm.md)）。実装は入ったが、受けいれ条件 A2 の `@fn.big 200000 10` が 10 秒以内に終わることを満たしていない。上の評価器の項目を直した後に測り直す。
### DNP の RIP 検査に向けた特色と加工版

- **DNP での実機検査**：入稿形式と版名を確認し、抜き、重ね刷り、濃度と総インキ量の境界を含む見本を作る。
  Acrobat と shem の分版を DNP に依頼する RIP 検査の結果と照合し、不一致を直して再検査する。
  検証と公開許諾を終えた工程だけを入稿用プリセットにする（[root ADR 0667](adr/0667-verified-printer-presets.md) 、未実装）。

### フォント、PDF、EPUB の出力

- **Megillah で EPUB を閲覧する（未実装）**：Golem が出力したリフロー型の EPUB を読めるようにする。Megillah の単体版と Aleph で閲覧コアと表示部を共用し、同じ EPUB で読書順、リンク先、縦組みと横組みの表示を照合する。Aleph が組み込むソースの版とハッシュは `suite.lock.toml` に記録する。 [Megillah ADR 0001](https://github.com/tett23/megillah/blob/main/docs/adr/0001-epub-reader.md) · [root ADR 0665](https://github.com/tett23/golem/blob/main/docs/adr/0665-suite-lock.md)
- **CFF2 の可変フォントの PDF への埋め込み（未実装）**：CFF2 の輪郭のフォントは、PDF に埋め込むと読めないので、PDF の組版で G08019 として拒む（[golem-font ADR 0003](golem-font/adr/0003-reject-cff2-fonts-in-pdf.md)）。CFF2 を CFF に変換して受け付けるには、変換の前と後で、使うすべてのグリフの描画が一致することを回帰テストで確かめる。以前の HarfBuzz による変換ではグリフが崩れた。現在のフォント処理には sofel を使う（[root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)）。関連する決定は次の ADR にある（[golem-font ADR 0001](golem-font/adr/0001-shaping-and-metrics.md)、[golem-driver ADR 0004](golem-driver/adr/0004-pdf-emphasis-and-character-styles.md)、[Golem ADR 0358](adr/0358-font-instance-selection.md)）。
- **フォントの埋め込みと配置の照合（未実装）**：[root ADR 0676](adr/0676-font-integrity-preflight.md) のうち、元のフォントの表の検査（`font-tables`、G09112）だけを実装した。
  残るのは、CFF の CharStrings の個数と CID キーの charset、FDSelect、FDArray の参照の検査、PDF を読み直して埋め込んだサブセットの表、CID と GID の対応、ToUnicode を確かめる `font-subset`（G09113）、合成フォントと外字の倍率、基線、送りと原点を PDF の W、W2、文字行列と照合する `font-metrics`（G09114）、[root ADR 0667](adr/0667-verified-printer-presets.md) の印刷所別プリセットの検査表への三つの規則の追加である。
  G09114 は、合成の記録（構成元のハッシュ、元の GID と出力先の GID、変換と丸め後の寸法）を golem-driver から渡す形を決めてから着手する。
  三つの規則が揃ったら、メンテナーが同じ見本で Acrobat Pro のプリフライト、表示とコピーを確かめ、検出範囲の違いを記録する。
- **HTML と EPUB での可変フォントのインスタンス（未決）**：役割の `instance` と `axes` は、PDF だけが使う（[Golem ADR 0358](adr/0358-font-instance-selection.md)）。`fonts = "embed"` の HTML と EPUB はフォントのファイルをそのまま同梱するので、可変フォントの座標はブラウザーと読書環境が CSS の規則で決め、PDF と違う太さで描かれうる。CSS の `font-variation-settings` で座標を渡すか、固定したフォントを同梱するかを、ADR で決める。

- **PDF/X-4 のファイルの要件の検査器（未実装）**：完成した PDF を、版を固定した規則の台帳で判定し、不適合、判定不能、ファイルの要件に適合のどれかを返す。台帳を判定の決定に合わせて閉じ、fixture をそろえ、新しい ADR で固定するまでは公開しない（[golem-pdf ADR 0017](golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md)）。台帳の `docs/golem-pdf/research/` から `docs/golem-pdf/x4-ledger/` への移動、台帳が閉じていることの CI の検査、判定のライブラリ（`Golem.Pdf.X4.Validate`）はある。残りは次のとおりである（受けいれ条件は [golem-pdf ADR 0017](golem-pdf/adr/0017-determine-complete-pdf-x-4-file-conformance.md) の「受けいれ条件」の節）。
  - プリフライトの実装が無い規則は、判定不能（読めない）を返す。この規則に実装を足す。
  - ファイルの規則ごとの、満たす fixture、破る fixture、非該当の fixture の組（A2）。今は、実装がその規則のすべてを確かめる 22 の規則のうち、21 の規則にだけある。残る `X4-IDX-6.4.2.1-11` は、一覧に無い参照名を判定不能にするので違反にならず、破る fixture を作れない（[golem-pdf ADR 0021](golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md)）。A2 にどう合わせるかを決める。
  - InDesign と Acrobat の fixture の結論を期待と比べるテスト（A4）は、実装のある規則だけを比べる。実装を足した規則も、期待と比べる。
  - PDF/X-4p の外部のプロファイルを、呼び出し側がパスで渡す入力。
  - 台帳を固定する golem-pdf の ADR（A3）。
- **`golem validate pdf-x4`（未実装）**：検査器を呼ぶコマンド。検査器の台帳を固定する ADR が採択された後に実装し、仕様書とマニュアルに書く（[golem-cli ADR 0010](golem-cli/adr/0010-golem-validate-pdf-x4.md)）。
- **Markdown の出力の引用（未実装）**：[root ADR 0696](adr/0696-typeset-quoted-and-fenced-prose.md) は、Markdown の出力で引用の段落を `>` で書くと決めた。今の main には Markdown を出力するターゲットがないので、ターゲットを入れるときに引用の書き方を合わせて実装する。

### 本の部品の拡張


### マニュアル

- **クイックスタートのマニュアル**：Golem に初めて触れる人が、短い時間で最初の PDF を組むところまでたどり着ける、薄いマニュアルを作る。今の使い手のマニュアルは機能をすべて説明する厚い本で、初めての人にいきなり読ませるものではないためである。導入、プロジェクトの雛形の作成、原稿とスタイルの最小の書き方、`golem build`、出力の確かめ、エラーの読み方までを扱い、その先は今の二冊のマニュアルの該当の章へ案内する。v1.0.0 の機能をそろえた後に書き、機能の変更に追いかけられないようにする。マニュアルなので ADR は作らず、読み手、範囲、組み方を [マニュアルの方針](manual-policy.md) に足して、同じプルリクエストで作る。

### 数式と図

- **数式の組版**：EPUB と HTML は MathML で出せるが、PDF には数式の組版エンジンが必要であり、それだけで独立した大きな仕事になる。実装するまでは、数式を画像にして図版として入れる。
  - 数式の組版のエンジンは Haskell で書く。リポジトリを Golem から独立させるかは、着手するときに決める。
  - 数式と図の記法は、TeX の数式の記法と TikZ を採る。数式の組版のために新しい記法を覚えようとする使い手は、今ではほとんどいないはずだからである。どこまでを受け付けるか（TeX の数式の範囲、TikZ のライブラリの範囲）は ADR で決める。
  - TikZ の部分集合は、数式と同時に入れる。雑誌の論文と技術書の図は、数式と図の両方を求めるからである。
  - OpenType の MATH 表は、HarfBuzz と FreeType を置き換えた sofel（[root ADR 0581](adr/0581-use-sofel-for-shaping-and-font-processing.md)）で読む。モジュールの分け方と実装の順序の案は、[docs/research/math-and-tikz-plan.md](research/math-and-tikz-plan.md) にある。
  - 数式の組版のサンプルとして、短い本を三冊用意し、fixture とマニュアルの例に使う。内容は凝らなくてよい。
    - 「論理、集合と写像」のような本：命題と論理式、集合の記法、写像の定義と図式で、数式の組版の基本を確かめる。
    - 「圏論入門」のような本：可換図式で、TikZ が矢印の図を描けることを確かめる。
    - 「楕円曲線関数入門」のような本：曲線のグラフや図で、TikZ が座標の図を描けることを確かめる。

### 機能をそろえた後の確かめ

- **wasm32 で落ちることがわかっているテストを 0 にする**：毎晩の `wasm-tests.yml` は、`golem.wasm` のパッケージのテストのスイートを wasm32 で走らせ、落ちることがわかっているテストを `scripts/wasm/test-failures.tsv` に、製品の問題（product）とテストの問題（test）に分けて載せる（[docs/adr/0293](adr/0293-run-the-test-suites-of-the-packages-of-golem-wasm-on-wasm32-every-night.md)）。一覧が空になるまで、一つずつ別のプルリクエストで直す。
- **より複雑な組版の fixture**：v0.1.0-rc4 で作る二冊の fixture（縦組みの一段の本と、横組みの二段の本）より複雑な組版の例を作り、fixture に入れる。二冊が組み合わせていない機能、たとえば縦組みの本文の段組みや、章ごとの書字方向と段数の切り替えのように後から足す機能を組み合わせ、機能のあいだの相互作用を、出力の golden、決定性の検査、見た目の回帰テストで固定する。どの組み合わせを足すかと、fixture の数と大きさは、着手するときに ADR で決める。
- **PDF/X-4 の未照合事項**：印刷領域のリンク注釈は [ADR 0350](adr/0350-omit-page-link-annotations-from-pdf-x-4.md) に従って省く。v1.0.0 の前に、しおり、URI アクション一般、外観ストリームの条件、[golem-pdf ADR 0002](golem-pdf/adr/0002-pdf-x-4.md) の要件一覧について、公開資料と生成物で確定できていない点をメンテナーが照合し、監査記録に残す（[ADR 0226](adr/0226-move-the-iso-15930-7-check-to-before-v1.md)）。
- **Adobe の製品で確かめる見た目**：Adobe の製品を使う手の確かめは、費用がかかるので、v1.0.0 のリリースのときにメンテナーがまとめて行う（[docs/adr/0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md) の「決めたことの記録」）。見本は、見た目の回帰テストの入力の `specimens-horizontal` と `specimens-vertical` を使える。
  - 縦組みのダッシュを、InDesign の縦組みと比べること（[golem-driver ADR 0015](golem-driver/adr/0015-vertical-dashes.md)）。
  - 圏点の十の形を、InDesign の圏点と比べること（[golem-driver ADR 0019](golem-driver/adr/0019-pdf-kenten-shapes.md)）。
  - Illustrator で図版の PDF と SVG（[golem-pdf ADR 0009](golem-pdf/adr/0009-svg-figures.md) の範囲の中）を書き出し、`modules/golem-driver/test/fixtures/figures-external/` に `illustrator.pdf` と `illustrator.svg` として加えること。README の表に版と書き出しの設定を書くと、golem-driver のテストがその二つも検査する（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
  - 12 の線の種類の脚注の区切り線と同じ太さと長さの線を InDesign で引いて並べ、多重線の比、点の間隔、和文の点線の形を比べること（[golem-driver ADR 0028](golem-driver/adr/0028-rule-colour-and-style.md)）。色が DeviceCMYK の版だけに出ることと、技術書のコードブロックの強調の網の版は、golem-driver のテストが内容のストリームの色で確かめる（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
- **リリースノートの、廃止したコードを消す手順**：v1.0.0 のリリースノートに、`manifest.toml` の `silence-notices` から G02065、G02108、G02129、G03114、G03115、G03116、G03117 を消す手順を載せる。この七つは v1.0.0 で廃止した notice のコードで、`silence-notices` に書いた設定は G03024 になるためである（[ADR 0341](adr/0341-revise-retire-listing-src.md)、[ADR 0342](adr/0342-revise-retire-dash-line-ranges.md)、[ADR 0343](adr/0343-revise-retire-table-src.md)、[ADR 0344](adr/0344-revise-retire-legacy-style-formats.md)、[互換性](compatibility.md) の廃止の手順）。

## v1.x

v1.0.0 の後、v2 より前の minor のバージョンで扱う事項である。

- **基礎の IR と、組み込みの命令の Emet への移行**：基礎の IR を定め、組み込みの命令のほとんどを Emet に移す（間に合えば v1.0.0）。 [root ADR 0471](adr/0471-override-built-in-commands-except-mechanisms-and-frames.md)、[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md)。
- **青空文庫の原稿の作り直し**：コミットした青空文庫の `.gm` を、地付きと字上げを `[fill]` と `[aki]` に写す今の `aozora-prose` と `aozora-verse` で作り直す。原文はコミットしていないので、原文を取得して変換する（[root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md)）。
- **天地の向きの中央寄せ**：扉のように、段落をページやフレームの天地の中央に置く指定を足す。行の中の寄せと均等割り付けは [root ADR 0491](adr/0491-fill-distribute-and-distributed-alignment.md) で扱った。着手するときに ADR を作る。
- **青空文庫の字詰めと罫囲み**：`aozora-prose` と `aozora-verse` で、字詰めと罫囲みの注記を捨てずに写す。着手するときに ADR を作る。
- **番号と題を区切る SVG**：見出しやキャプションの番号と題の間に、書き手が任意の SVG を指定できるようにする。v1 の文字列による区切りは [Golem ADR 0372](adr/0372-number-title-separator.md) で扱う。
- **人工言語と独自方言の言語タグ**：ロジバンなどの言語や独自方言について、著者が言語タグとその扱いを設定できるようにする。たとえばロジバンは `jbo`、著者独自の日本語の方言は私用部分を持つ `ja-x-my-dialect` と表せる。表示名と組版の継承規則、標準タグと設定の優先順位、各出力に書くタグを決める。
- **著者と年の引用から一覧へのリンク**：著者と年の方式の引用の印を、HTML と EPUB で参考文献の一覧の項目へのリンクにする。番号の方式の印はリンクになるが、著者と年の方式の印はまだリンクにならない。着手するときに ADR を作る。
- **PDF のルビの親文字の中の引用**：ルビの親文字の中の引用の字面を PDF で組む。[root ADR 0482](adr/0482-fix-note-loss-as-a-default-output-compatibility-exception.md) は、ルビの中の注の配置を対象から外した。
- **数の表記の追加**：登録表に、和文と欧文のほかの表記（アラビア・インド数字、デーヴァナーガリー数字、ギリシャ文字、ヘブライ数字など）を加える（[ADR 0177](adr/0177-note-mark-style-and-numerals.md)）。CSS の表記と同じ規則の表記には、CSS の名前を使う。
- **オンメモリのプロジェクト**：プロジェクトを、ファイルシステムに読み書きせずに、メモリの上だけで組めるようにする。マニフェスト、`style.toml`、原稿、図版、フォント、表のファイルを仮想ファイルシステムから読み、出力も仮想ファイルシステムに書く。理由は二つある。一つは、テストのたびに一時ディレクトリにプロジェクトを作らずに済み、テストを書きやすく、速くすることである。もう一つは、Golem を部品として使うソフトウェアのためである。たとえば、外国語の論文の PDF を、日本語訳と原文を左右に並べて組み、原文をいつも確かめながら読めるソフトウェアを後に作る予定がある。このソフトウェアは訳を改めるたびに組み直すので、そのたびにファイルシステムに書き出すのは効率が悪い。仮想ファイルシステムの形（読み込みと書き出しの境界、パスの扱い、プロジェクトの外を指すパスの拒否）、どのモジュールがファイルシステムを直接触っているかの洗い出し、プラグインのキャッシュとフォントの扱い、ライブラリとして公開する API の形を ADR で決める。同じ入力なら、ディスクから組んでもメモリから組んでも同じバイト列になることを、決定性の検査に加える。CLI の振る舞いは変えない。
- **中国語と韓国語の組版**：`[lang]` と `@lang` で `zh` と `ko` を指定した部分は、欧文と同じに扱う（[ADR 0187](adr/0187-inline-language-switch.md)）。両用の文字は欧文の語に含め、漢字とハングルは和文の文字クラスで組むので、どちらの言語の規則にもなっていない。その部分に、中国語（簡体字と繁体字）と韓国語の組版の規則（約物の幅と配置、禁則、字間、ハングルの語間の空白と改行の位置）を当てる。拠る文書（W3C の clreq と klreq）と、本の言語が `zh` か `ko` の本をどこまで組めるようにするかを、ADR で決める。ハングルの音節の箱の単位は、v2 以降の「箱の単位と書記素クラスタの食い違い」と合わせて扱う。
- **HTML の本文の段落の空きの規則**：仕様書の「既知の不具合」の「HTML で本文の段落の前の空きが、すべての段落に当たる」と「HTML で本文の段落のあいだの空きが、どのスタイルの段落の後にも当たる」を直す。本文の規則を `p` ではなく `p:not([class])` に当てる案があるが、詳細度で [docs/adr/0217](adr/0217-html-spaces-of-paragraph-styles-redefined-in-files.md) の H1 を破らないかを確かめてから ADR で決める。
- **字間の空いた行の残り**：[golem-layout ADR 0045](golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md) で、本文の中のコードの `-` と `.` の後でも改行するようにした後も、最後の段階で送り出して和文の字のあいだが四分を超えて空いた行が、二つのマニュアルに残る。多くは、付録 E の項目の見出しのように、コードの中に伸びるグルーがなく、識別子とコードのあいだの空白一つにすべての空きが寄る行である。JLReq の 3.8.4 の 4 に従ってコードの和文の字のあいだも空けるか、見出しの組み方を変えるかを比べ、ADR で決める（[golem-layout ADR 0045](golem-layout/adr/0045-break-inline-code-after-hyphens-and-full-stops-to-avoid-loose-lines.md) の「メンテナーが決めること」の 7）。空いた行を `golem preflight` の検査で報告するかも、同じく決める（同じく 9）。
- **行末の約物の空きを行の調整に使う**：JLReq の 3.8.3 の b と c は、行末の終わり括弧類、読点類、句点類の後ろの二分と、行末の中点類の前後の四分を、詰める処理の段としてベタ組にする。Golem の行末の空きは、グルーではなく行の最後の箱の端に置く固定の量であり、行の調整に使わない。二分かベタ組のどちらかを選ぶ空きは連続に動くグルーでは表せず、分割の候補ごとに二つの幅を量る変更が行分割に要る。既定のセット `gyomatsu-yakumono-hankaku` では行末の空きが 0 なので、既定の組版には関わらない。`gyomatsu-yakumono-zenkaku` の行末をどう扱うかを ADR で決める（[ADR 0278](adr/0278-use-the-places-of-line-adjustment-in-the-order-of-jlreq.md) の「メンテナーが決めること」の 7）。
- **語の最初の字が両用の字の語の書体**：区間の外の `“said` は、`ceWordAdvance` が語の最初の字の `“` でシェイピングを選ぶので、語の幅と端の字の送りを和文の書体で測る可能性がある。描く側の書体の選び方と合うかを調べ、ADR で決める（[docs/adr/0222](adr/0222-line-breaking-points-the-invariants-did-not-decide.md) の「メンテナーが決めること」の 6）。
- **`style.toml` の分割**：ほかのファイルを取り込む機能（[golem-project ADR 0002](golem-project/adr/0002-style-toml.md)）。
- **`@style-def` の複数行の記法**：一つのスタイルの定義を、複数の行に分けて書けるようにする。今は、一つのスタイルは一行の `@style-def` で定義し、同じ名前を二つの `@style-def` に分けて書くことはできない（[docs/adr/0014](adr/0014-in-file-settings.md)）。欄の多いスタイルや正規表現スタイルでは一行が長くなる。行の分け方（続きの行の字下げ、本体を持つブロックコマンドにするか）は ADR で決める。
- **行分割の拡張**：[ADR 0276](adr/0276-hyphenate-words-by-the-patterns-of-their-language.md) で同梱しなかった言語のパターン、パターンによるハイフネーションを含む TeX との参照テスト（[golem-layout ADR 0001](golem-layout/adr/0001-knuth-plass-line-breaking.md)、[golem-layout ADR 0007](golem-layout/adr/0007-knuth-plass-reference-test.md)、[golem-layout ADR 0008](golem-layout/adr/0008-explicit-hyphens.md)）。
- **ビルドと LSP の速度**：インクリメンタルなビルドと結果のキャッシュ、ファイルの変更の監視、ページへの配置の並列化、LSP の差分の同期とインクリメンタルな再解析、コンパイルでの回復しない解析、プラグインの初期化済みのメモリの複製。いずれも速度が問題になってから ADR で検討する（[golem-driver ADR 0001](golem-driver/adr/0001-build-pipeline.md)、[golem-driver ADR 0002](golem-driver/adr/0002-pdf-pipeline.md)、[golem-lsp ADR 0001](golem-lsp/adr/0001-language-server.md)、[golem-parser ADR 0002](golem-parser/adr/0002-parser-on-peg-hs.md)、[golem-plugin ADR 0001](golem-plugin/adr/0001-wasm-host-and-abi.md)）。
- **表の拡張**：表のための `style.toml` の設定（列の間隔、表の寄せ）、セルごとと列ごとの罫、セルの中のブロック、`@table` のファイルのセルの結合、見出しの行が二行以上の表、セルの縦の揃え（上、中央、下）を選ぶこと、縦組みの本の中の横組みの表、表の行の途中での改ページ、表の続きを示す文言、見出しの行に本体と別の段落スタイルを当てること、v1.0.0 でセルに当てない段落スタイルの欄（`line-breaks`、`space-between`、`space-before`、`space-after`、`align`、字下げ、罫線、背景と囲み）をセルに当てること、表ごとのキャプションの位置（[golem-driver ADR 0008](golem-driver/adr/0008-pdf-tables.md)、[docs/adr/0262](adr/0262-table-numbers-captions-column-widths-and-cell-styles.md)）。使い手の組版の自由に応えるため、セルにも段落スタイルのすべての欄を当てられるようにする（2026-11-09 の tett23 の決定）。
- **文字の変形と詰め**：InDesign の文字パネルの水平比率と垂直比率、文字回転、文字ツメ、文字前と文字後のアキ量。水平比率と垂直比率は、縦組みでの比率の意味を資料で確かめられず、HTML と EPUB で字形を伸縮する CSS がない。長体と平体は、幅の異なる書体を役割に指定して代える（[docs/adr/0020](adr/0020-indesign-character-features.md)）。
- **面付け**：組んだページを、印刷の刷版の大きさの紙に、折りと製本の順に並べた PDF を出す。折丁（一枚の紙を折って作る 8 ページ、16 ページなどのまとまり）の大きさ、中綴じと無線綴じ、フォリオ（ページの上下や左右の並べ方）の選択、面付けの PDF に付けるトンボと折りの印を含む。今の Golem は、一ページを一枚の PDF のページとして出し、面付けは印刷所の側で行う前提である。
- **EPUB で扱わない項目の一覧**：PDF では組むが、EPUB では扱わない項目（フレームごとの書字の方向など）を、一つの文書にまとめる。Kindle などの読書環境で複雑な組版を支えないと決めた項目が、仕様書の節ごとに散らばっているためである。 [root ADR 0490](adr/0490-test-the-writing-mode-of-a-frame.md)。
- **レイヤーとレイヤーグループ**：InDesign のレイヤーのように、ページの上の線、フレーム、図版、本文を、名前の付いたレイヤーとその入れ子のグループに分け、重なりの順、表示と印刷の有無、ロックを、レイヤーごとに選べるようにする。PDF ではオプショナルコンテンツ（OCG）に写すかを含めて、フレームとパスをレイアウト IR の形にまとめた後に、着手するときに ADR を作る。
- **効果**：InDesign の効果パネルにあたる、不透明度、描画モード、ドロップシャドウ、光彩、ベベルとエンボス、サテン、ぼかし（基本、方向性、グラデーション）を、線、フレーム、図版、文字に当てられるようにする。PDF/X-4 の透明の扱いと、ラスタライズせずに書ける効果の範囲を、着手するときに ADR で決める。
- **OpenType の SVG のカラーグリフ**：OpenType の SVG のカラーグリフを PDF に描く。描き方は、着手するときに ADR で決める。今の SVG のグリフはカラーで描けるグリフに入らないので、U+FE0E のクラスタでも G08139 を出さない（[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md)）。SVG を描くようにするときは、U+FE0E のクラスタの SVG のグリフを G08139 の対象にするかも合わせて決める。
- **カラーグリフのアウトライン化**：`[outline: …]` の中のカラーグリフとビットマップグリフのペイントや画像を、パスに変換する。変換できる範囲は、着手するときに ADR で決める。今は元の表示で残し、G08128 を出す（[root ADR 0598](adr/0598-warn-and-preserve-non-outline-glyphs.md)）。

- **EPUB 3（3.0 互換）の出力**：EPUB 3.0 を指定する配信先のために、[golem-epub ADR 0001](golem-epub/adr/0001-epub-packaging.md) の EPUB 3.3 と出力先の規格を選び分けられるようにする。[root ADR 0684](adr/0684-publication-output-formats.md) が v1.x に加えると決めた。
  パッケージ文書の `version="3.0"` だけでは両者を区別できないため、メタデータ、目次、本文とスタイルで使える機能を版ごとに定める。
  着手時の ADR で版の選択方法と検証手順を決め、版ごとに [root ADR 0361](adr/0361-epub-byte-determinism.md) のバイト一致を確かめる。
- **EPUB 2.0.1 の出力**：EPUB 2 系を指定する配信先のために、EPUB の版の選択肢に 2.0.1 を加える。[root ADR 0684](adr/0684-publication-output-formats.md) が v1.x に加えると決めた。
  パッケージ文書、NCX の目次と本文を同じ読書順で生成し、章間のリンクを検査する。
  縦組み、ルビ、数式などの変換方法と、変換できない場合の診断を着手時の ADR で決める。
- **PowerPoint（PPTX）の出力**：原稿から発表資料を作れるように、見出し、本文、図版、表をスライドに配置する。[root ADR 0684](adr/0684-publication-output-formats.md) が v1.x に加えると決めた。
  描画できない装飾は省き、表現できる本文と見出しは読み順を保って残す。
  スライドの区切り方、収まらない内容の扱いと省略する要素を着手時の ADR で決める。
  同じ入力でのバイト一致と、PowerPoint で開いたときの表示を確かめる。
- **点字版の出力**：同じ原稿から、墨字の本と並べて点字の版を作れるようにする。
  着手するときは、まず点字に関わる JIS の規格と表記の規則を調べ、`docs/research/` にまとめる。
  その調査をもとに、仮名と漢字の点訳の方法、点字の版の出力の形式（点字のデータのファイル、点字プリンターに送るデータなど）、図版やルビのように墨字の本と同じには写せない要素の扱いを ADR で決める。

## v2 以降に回した事項

v1 の範囲から外し、v2 以降に送ると決めた事項である。
v2 では、InDesign との互換性を高める。
それぞれの理由は、仕様書の対応する節と ADR に記載している。

- **式の超越関数**：三角関数、指数関数、対数関数と、浮動小数点数の指数による累乗（[golem-eval ADR 0001](golem-eval/adr/0001-expression-language-and-numerics.md)）。
- **改ページの大域の最適化**：見開きの単位の最適化と、段組みの段の高さの調整を含む。段の高さをそろえて、二段以上の段の途中から段数を変えること（[root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md) が扱わなかった形）も含む（[golem-layout ADR 0003](golem-layout/adr/0003-pagination-and-s2.md)）。
- **フレーム**：レベル 2 と 3 のフレーム。型はまだ無い。`style.toml` の `[frames]` の表は独立したテキストフレームに使っているので、レベル 2 と 3 のフレームは別のキーの名前にする（[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md)、[golem-layout-spec ADR 0001](golem-layout-spec/adr/0001-page-geometry.md)、[golem-project ADR 0002](golem-project/adr/0002-style-toml.md)）。
- **段組みの拡張**：v1 で実装する段組み（仕様書の [「style.toml」の節](specifications.md#styletoml) の段組み、[docs/adr/0018](adr/0018-multi-column-layout.md)）を超える部分。段抜きの見出し、段組みの版面と二段以上の段組みでの回り込みと段をまたぐ除外領域を含む（[golem-driver ADR 0003](golem-driver/adr/0003-pdf-heading-styles.md)、[golem-driver ADR 0005](golem-driver/adr/0005-pdf-wrapped-figures.md)、[golem-driver ADR 0007](golem-driver/adr/0007-pdf-index-and-bibliography.md)、[golem-layout ADR 0004](golem-layout/adr/0004-wrapped-figures.md)）。段の高さの調整は「改ページの大域の最適化」に、段組みの版面での傍注の領域は「傍注の拡張」に含める。索引の段組みは [docs/adr/0025](adr/0025-index-columns.md) で、原稿の途中で段組みを切り替えることは [root ADR 0717](adr/0717-switch-the-column-layout-in-the-manuscript.md) で入れた。
- **notice の局所的な抑制**：textlint の無効にするコメントのように、`.gm` の中で notice を局所的に抑制するブロックコマンド。今の抑制は `manifest.toml` の `silence-notices` と `--no-notices` による本の全体の単位であり、縮めた図版の notice の G07039 も図版ごとには抑制できない。本の全体での抑制で困る例が出たら、別の ADR で加える（[golem-driver ADR 0034](golem-driver/adr/0034-fit-figures-to-column.md)）。
- **目次の拡張**：章ごとの小目次（v1 の `@toc` は文書に一つだけ）、リーダーの字の設定、折り返した題のぶら下げ、図目次と表目次（[golem-driver ADR 0009](golem-driver/adr/0009-pdf-toc-page-numbers.md)）。
- **縦組みの傍注**：v1 の傍注は横組みに限る（[golem-layout ADR 0006](golem-layout/adr/0006-sidenotes.md)）。
- **索引の拡張**：索引の三段以上の階層（v1 は二段まで）、副項目の折り返した行の字下げ、縦組みの本の索引を横組みにして巻末から始めること（[golem-doc ADR 0002](golem-doc/adr/0002-document-assembly.md)、[golem-driver ADR 0007](golem-driver/adr/0007-pdf-index-and-bibliography.md)）。
- **Web 経路のスタイル**：HTML と EPUB で、見出しの `font` と `size`、文字スタイルの `size`、`caption` と `sidenote` 以外の段落スタイルの `size` を使うこと、Web 経路のフォントのサブセット化（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[golem-driver ADR 0010](golem-driver/adr/0010-caption-style.md)、[golem-html ADR 0001](golem-html/adr/0001-xhtml-serializer.md)）。
- **プラグインの配布機構**：レジストリと、許容するバージョンの範囲を宣言して解決する方式、配布されたバイナリがどのソースから作られたかの検証、キャッシュの削除と整理のコマンド（[golem-plugin ADR 0002](golem-plugin/adr/0002-distribution-and-lock.md)）。
- **配布の拡張**：macOS の実行ファイルの署名（Developer ID）と公証、Homebrew の tap とインストール用のスクリプト、再現可能なビルド、`-split-sections` による実行ファイルの縮小（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)）。
- **傍注の拡張**：段組みの版面での傍注の領域、収まらない傍注を脚注に回すことと傍注のために本文の行を次のページに送ること、脚注の本文とキャプションの中の傍注の配置（[golem-driver ADR 0006](golem-driver/adr/0006-pdf-sidenotes.md)）、複数の段落の傍注（意味論 IR の傍注の本文はブロックの並びだが、`Golem.Doc.Validate` が段落をちょうど一つに限る。[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
- **注の本文のリストとコード**：脚注の本文に、リスト、コードなどの段落でないブロックを置くこと。意味論 IR の注の本文はブロックの並びだが、評価と `Golem.Doc.Validate` は段落だけを受け付ける。PDF の脚注の領域でのリストの字下げ、コードの背景と改ページを、注の行の格子の上で決める必要がある（[docs/adr/0263](adr/0263-notes-with-more-than-one-paragraph.md)）。
- **正規表現のエンジンを Oniguruma に基づくものにすること**：正規表現スタイルのエンジンを、Oniguruma を土台にしたものに置き換える。InDesign の正規表現の方言は、Oniguruma を改造して受け付けるようにする。v1 の正規表現スタイルのエンジンと方言は [docs/adr/0015](adr/0015-regex-styles.md) で決め、再実装した照合器（golem-regex）を使う。置き換えたときの方言の範囲と、v1 の方言で書いた設定との互換は、置き換えの ADR で決める。
- **オプティカルカーニング**：グリフの輪郭から二字の間の空きを決めるカーニング。InDesign のオプティカルは欧文のグリフ向けだが、和文でも仮名の字面を詰めて遊ぶ組み方に使うことがあるので、和文にも働く方式とする。InDesign はアルゴリズムを公開していないので、InDesign と同じ値にはしない。方式は ADR で決める。v1 では `kerning = "optical"` をエラー（G03021）とする（[docs/adr/0020](adr/0020-indesign-character-features.md)）。
- **縦組みの本の中の横組みの部分**：縦組みの本（右開き）に、横組みの原稿（付録、索引、欧文の論文など）を混ぜて組むこと。横組みの部分は左開きで読むので、本の後ろの側から始め、ページを逆の順に並べ、ノンブルも後ろから数える。横組みの部分の判型と版面、ノンブルの数え方（本の通しにするか、横組みの部分で振り直すか）、目次と相互参照のページ番号の表し方、PDF のページの並べ方を ADR で決める。「索引と参考文献の拡張」の「縦組みの本の索引を横組みにして巻末から始めること」は、この一部である。
- **漢文の訓点**：漢文に返り点（レ点、一二点、上下点など）、送り仮名、句読点を付けて組む機能。縦組みでは、返り点を漢字の左下に、送り仮名を右下に小さく置く。記法、意味論 IR、各媒体での表現は、JLReq の漢文の扱いを参照して ADR で決める。
- **二色刷り**：二つの版で刷る本の出力。今の Golem は扱っていない。色と版の指定の仕方は ADR で決める。
- **文字の斜体の角度（skew）**：字形を傾ける変形の角度を設定できるようにする。雑誌のような組版に要るためである。今の合成の斜体（`synthetic-italic`）は傾きが 1/5 に固定である。傾きを変える設定は [golem-driver ADR 0004](golem-driver/adr/0004-pdf-emphasis-and-character-styles.md) と [golem-driver ADR 0012](golem-driver/adr/0012-synthetic-bold-weight.md) で作らないと決めていたので、決め直す ADR が要る。
- **フォントにも Unicode にもない字形**：フォントにも Unicode にもそのままの形では収録されていない字を組む扱い。例として、笙野頼子『水晶内制度』の「原」の字の扱いがある。原稿での書き方と、各出力での表し方を ADR で決める。
- **JAN コード**：奥付やカバーに置く JAN（EAN-13）のバーコードの扱い。生成と配置の仕方は ADR で決める。
- **HTML と EPUB の文字や文字種ごとのフォント**：`unicode-fonts` に指定したフォントの選択と同梱を扱う。絵文字の並びや異体字セレクタの表示で、ブラウザーと読書環境のフォントに任せる範囲は ADR で決める。
- **フォントのフォールバック**：フォントにグリフがない字を、役割ごとに宣言した代わりのフォントの列から順に探して組む。代わりのフォントの選び方と、`golem build` の G08100 および `golem preflight` の G09002 との関係は ADR で決める。カラーの絵文字のフォントを代わりのフォントに使う場合の扱いも、合わせて決める。
- **diagnostics の英語化**：diagnostics、ヒント、使い方の表示を英語でも出す。既定では実行時のロケールを読んで言語を選び、オプション（たとえば `--lang en`）と設定で指定できるようにする。出力するファイル（PDF、HTML、EPUB、テキスト）はロケールによらないという [docs/adr/0002](adr/0002-determinism.md) の規則は変えず、言語が変わるのは端末に出す文言だけとする。JSON の diagnostic のコードと位置は言語によらない。着手するときに ADR を作成する。
- **章末の注の一覧の改ページと見出し**：v1 の章末の注の一覧は、前で改ページせず、見出しの文言は「注」（日本語以外は「Notes」）に固定し、`[endnote]` の一覧の見出しは「後注」（日本語以外は「Endnotes」）に固定する。一覧の前で改ページする設定と、二つの見出しの文言を変える設定を加える（[golem-driver ADR 0026](golem-driver/adr/0026-chapter-end-notes.md)、[root ADR 0412](adr/0412-a-separate-channel-for-endnotes.md)）。
- **孤立行の規則の見直し**：段落の最初と最後の行をページの境に一つだけ残さない規則（[golem-layout ADR 0003](golem-layout/adr/0003-pagination-and-s2.md)）は、ページの末尾に 1 行か 2 行の空きを残す。出版された本でもあまり気にされていないので今はこのままとし、必要になったら和文の本で緩めるかを検討する。
- **条件テキスト**：一つの原稿から、媒体（PDF、EPUB、HTML）や版（紙の版と電子版、教師用と生徒用など）ごとに本文の一部を出し分けること。InDesign の条件テキストと条件セットにあたる。どの単位で条件を書くか、媒体ごとの出し分けを媒体契約（仕様書の [「設計原則」の節](specifications.md#設計原則)）の中でどう認めるかを ADR で決める（[2026-10-17 の調査](audits/2026-10-17-latex-gap-for-v1.md)）。
- **差し込み**：外部のデータ（CSV など）の値を、組版に差し込んで組むこと。InDesign のデータ結合にあたる。名簿、カタログ、一つの型から多数の文書を組む用途に使う。データの形式、差し込む記法、一件ごとに文書を分けるか一冊に続けて組むかを ADR で決める。
- **箱の単位と書記素クラスタの食い違い**：ハングルの音節やインド系の文字の子音の結合など、基底の字と続く結合文字をまとめても一つの拡張書記素クラスタにならない文字の行分割を扱う。`unicode-fonts` の指定に一致しない ZWJ でつないだ絵文字や地域指示子の組の行分割も扱う。箱の単位をシェイピングの結果か UAX #29 から決める仕組みは ADR で決める。
- **Emet の型クラス**：v2 で Emet に型クラスを実装する。Emet は今は型クラスを持たないが、足すときに作り直さずに済むよう、予約語、型の検査と評価器の形を決めてある（[ADR 0160](adr/0160-emet-function-language-core.md) の「型クラスの余地」）。`Eq`、`Ord` と `deriving` から始めるかは、着手するときに ADR で決める。

## v3 以降に回した事項

v3 の GUI は、次の原則に従って作る。

- **応答の悪いアプリケーションは最悪である**：操作への応答の遅さは、機能の不足よりも使う人を損なう。
- **時間のかかる作業は使う人を止めない**：組版、書き出し、検査のような時間のかかる作業は、裏で進め、その間も操作を受け付ける。止めることがどうしても要る場合は、止めていること、何を待っているか、どこまで進んだかを画面に示す。
- **デザインシステムで一貫性を保つ**：画面の部品、色、文字、余白、操作は、デザインシステムに定めたものだけを使う。画面ごとの例外を作らず、要るものはデザインシステムに足してから使う。

- **デザインシステムの構築**：GUI を作る前に、画面の部品、色、文字、余白、操作の規則をまとめたデザインシステムを作る。GUI の画面と、マニュアルやウェブの文書の見た目は、このデザインシステムに従ってそろえる。どこまでを Golem のスタイルの仕組みで表すかは ADR で決める。
- **アクセシビリティの基準**：GUI が満たすアクセシビリティの基準（準拠する規格と水準、キーボードだけでの操作、スクリーンリーダー、色のコントラスト、文字の拡大など）を定める。デザインシステムの構築と同時に決め、デザインシステムの部品はこの基準を満たすように作る。
- **GUI**：原稿とスタイルを編集し、組版の結果を確かめる画面。v2 までの Golem は CLI と CI で完結させる。ページ画像の差分を取る仕組みを自前で持つ場合も、GUI より後に扱う。
- **GUI の作り方**：GUI は Tauri で作り、すべての描画を canvas に任せる。描く内容は Golem が決め、canvas はそれを描くだけにする（グリフのアウトラインを座標と一緒に受け取ってパスとして描くか、Golem がページを画像にしたものを並べる）。ブラウザの文字の描画（`fillText`）には頼らないので、プレビューは PDF と同じ見た目になり、OS ごとの WebView の違いは表示の速さしか左右しない。Golem の本体は今のまま CLI と LSP で動かし、GUI はそれと通信する別のプロセスにする。原稿の入力欄には WebView の入力の仕組みを使い、日本語の IME と縦書きの入力を扱う。Linux の WebKitGTK の canvas の性能が足りなければ、そのときに代わりを検討する。着手するときに ADR を作成する。

## 時期を決めていない事項

- **グリッドより大きい字の段落とマスターフレームの文字**：段落スタイルの `size` は、グリッドの字の大きさを超えられない（G03011）。また、`regex-styles` は、マスターフレームの中の文字を大きくしない。どちらも、履歴書の見本（`samples/resumes/`）を作ったときに見つかり、見本はグリッドを 28Q、本文を 14Q にして避けた。見出しの字を大きくする用途に要るかを、着手するときに ADR で決める。
- **ジェネラティブアートを使った特殊装丁**：表紙の絵と加工版の見当を合わせるため、同じシード値と版面座標から絵と加工用のマスクを生成する。
  [root ADR 0660](adr/0660-print-plate-contract.md) の版の用途に従って、白インク、ニス、箔押し、エンボスと立体プリントの高さを絵に重ねて確認し、版ごとに出力する手順を定める。
- **ゲラの章ごとの再利用（未実装）**：[root ADR 0662](adr/0662-galley-output.md) は、変更のない章の評価と行分割を、原稿、依存する参照、フォント、拡張と解決済みのゲラの書式の内容ハッシュをキーに再利用し、変更した章からページ割り付けを組み直して、後に続く入力と繰り越しの状態が一致する位置から再利用すると決めた。今の `golem build --galley` はキャッシュを持たず、毎回すべてを組む（[ゲラ](specifications.md#ゲラ)）。行分割とページ割り付けの途中の結果を章ごとに保存して読み戻す仕組みが要る。`root_adr0662_i2_cache` は、キャッシュを入れた後も、編集の後のゲラが新しく組んだゲラとバイト列で一致することを確かめる。0662 は、これを終えるまで `accepted-pending` のままとする。
- **赤字の検査の Aleph との照合と入稿判定（未実装）**：[root ADR 0678](adr/0678-redline-preflight.md) の検査は、Golem の中で書いた試験データで実装した。[Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md) と共通の試験データと、Aleph の側のチケットの読み書きはまだ無い。チケットのイベントの JSON の形（種別を `type`、変更の内容を `change` に置く形）は Golem の側で決めたもので、共通の試験データで照合する。そろったら、試験データを Golem に取り込み、受けいれ条件 A1（Aleph、端末と公式 CI が同じ本で同じ未解決の ID と確認が必要な ID を報告し、全件を解決すると入稿の検査を通る）を `root_adr0678_a1_crosscheck` で確かめる。印刷所別の入稿判定（[root ADR 0667](adr/0667-verified-printer-presets.md)）と入稿ジョブ（[root ADR 0677](adr/0677-publication-ci-image.md)）で `redlines` を error に固定し、無効化や緩和を拒むことも、その二つを実装するときに入れる。0678 は、これらを終えるまで `accepted-pending` のままとする。
- **出版 CI イメージの本番発行と三経路照合（未実装）**：[root ADR 0677](adr/0677-publication-ci-image.md) の共通実行手順（`scripts/publication/run.sh`）、`docker/publication/Dockerfile`、GitHub Actions テンプレート、および単体検査（`scripts/publication/test.sh`）は実装した。校正プロファイルを扱える `panini` が未配布のため `ghcr.io/tett23/golem-publication` の公式イメージ発行と配布目録の公開は保留しており、十一冊の見本での Aleph、Docker、GitHub Actions の三経路のバイト一致検証（A1）は外部ツールと実機待ちである。
- **出版プロファイルの残り（未実装）**：[root ADR 0664](adr/0664-publication-profiles.md) の出版プロファイルのうち、層の選択と解決、固定したキーの検査、`publication.lock.json` による固定と照合、および `suite.lock.toml`（[root ADR 0665](adr/0665-suite-lock.md)）の検証と `suiteSha256` の記録は実装した。残りは三つある。一つ目は、9 ツール（Aleph、panini-lint 等）の実際の署名済み配布物を用いた本番 `suite.lock.toml` の発行と Aleph 側の同梱一覧投影との結合確認である。二つ目は、`extensions` の一覧を Emet 関数、糖衣構文フィルタ、Wasm として組版に渡し、拡張の ABI を記録することである。一覧のパスを `manifest.toml` のプラグインとフィルタの宣言にどう対応させるかが決まっていないので、今の `extensions` は固定の記録にだけ使う。三つ目は、外部の校正に lint の設定と原稿のハッシュを返すことで、返す口（コマンドか出力の形）が決まっていない。
- **三製品ページと実例の連携（未実装）**：[root ADR 0672](adr/0672-versioned-public-examples.md) のうち、開発者向けマニュアルの実行できる例（`manual-dev/examples/ir-cbor/`）の `@listing` 直接取り込み、製品マニフェスト生成（`scripts/release/product-manifest.sh`）、および完了順逆転の防止検査（`scripts/release/test-product-manifest.sh`）は実装した。Aleph と peg-hs の製品ページと ktav の手引き、実機画面を合わせた三製品の受けいれ条件（A1: `root_adr0672_a1_links`）は外部リポジトリ連携待ちである。
- **Aleph で最初の一冊（10 分入門）と画面操作検査（未実装）**：[root ADR 0671](adr/0671-aleph-first-manual.md) のうち、[マニュアルの方針](manual-policy.md) の改訂（「ウィンドウ」表記、本編と付録の構成、独立 10 分入門の位置づけ）と使い手のマニュアルへの「AI に下書きを頼む」節（三つの入力例、期待差分、誤り例、戻す手順）は実装した。独立した 10 分入門の公開、GUI 操作再生テスト（`root_adr0671_i1_gui`）、および OS ごとの 10 分以内の達成確認（A1）は、署名済み Aleph 配布物と画面実装の完了を待つ。

## 手で確かめる項目

実装は終わり、自動のテストも通っているが、ADR が求める手作業の確かめがまだ残っている項目をここにまとめる。
確かめたら、結果を実装のプルリクエストか `docs/audits/` の記録に書き、この一覧から消す。

- **投稿用の見本の論文**：[root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md) の A1（`samples/papers/` の三つの見本の論文を PDF で組み、投稿できる品質で組めているかを目で確かめる。`muromachi-court` の注の形は、日本歴史か史学雑誌の実際の誌面と比べる）が残っている。CI の `sample-papers` のジョブは、この三つと四つ目の `unsupervised-proofreading` が診断なしで組めることだけを確かめる。見本の README に、名の最後がピリオドの著者で `..` が重なること、『史学雑誌』の巻を「巻」と書くことなど、目視で判断してほしい点を書いた。
- **ドロップキャップの見本**：[root ADR 0465](adr/0465-drop-caps.md) の A1（横組みの欧文、横組みの和文、縦組みの和文の三つの見本を PDF で組み、字の大きさと脇の行をメンテナーが目で確かめる）と、[root ADR 0510](adr/0510-drop-caps-in-text-frames.md) の A1（同じ三つの見本のテキストフレーム `opening` の中のドロップキャップを目で確かめる）が残っている。見本は `examples/driver/specimens/drop-caps/` の三つのプロジェクトで、どれも本文の段落のほかに、ドロップキャップの段落を持つテキストフレームを一つ置く。
- **図版の分割、見開き、裁ち落としの見本**：[root ADR 0509](adr/0509-details-of-figure-extent-and-captions.md) の A1（`split`、`spread`、`extent=bleed`、`caption-position` の三つの値の図版を持つ見本を、横組みと縦組みの PDF で組み、メンテナーが目で確かめる。見開きの図版は、左右のページを並べて表示し、のどで画像がつながっていることを確かめる）が残っている。見本は、golem-driver のテストのデータ `examples/driver/specimens/figure-extent/horizontal/` と `vertical/` であり、フォントを写してから `golem build` で組む。[root ADR 0382](adr/0382-figure-extent-and-captions.md) と 0509 は、この確かめを終えるまで `superseded-pending` のままとする。
- **PDF のカラーグリフの見え方**：[root ADR 0596](adr/0596-draw-colr-glyphs-in-pdf.md) の A1（COLR v0 の fixture と Noto の COLRv1 版の絵文字で PDF と閲覧用 PDF を組み、色と文字位置を目で確かめる）、A2（縦組みと横組みの同じ fixture で、ベクトルで描いたグリフと画像で描いたグリフのベースライン、字幅、改行を目で確かめる）、A3 の後半（同じ原稿、フォント、設定から macOS と Linux で組んだ PDF を比べる）が残っている。文字抽出、画像の解像度と再利用、PDF/X-4 の検査は、golem-driver のテストが確かめる。fixture は golem-driver のテストのデータ `modules/golem-driver/test/fixtures/colour-fonts/` のフォントで組む。0596 は、この確かめを終えるまで `accepted-pending` のままとする。
- **U+FE0E のカラーの絵文字と ktav の合成フォント**：[root ADR 0638](adr/0638-honour-text-presentation-in-colour-emoji-and-check-composite-fonts.md) の A1 と A2 が残っている。手順の詳細は ADR の「テスト設計」にある。
  - A1 は、「海❤海」「海❤️海」「海❤︎海」「海©海」「海©️海」「海©︎海」「海😀︎海」の段落を組んで確かめる。googlefonts/noto-emoji の `NotoColorEmoji.ttf`（CBDT）と `Noto-COLRv1.ttf`（COLR 版 1）のそれぞれで、印刷用 PDF と画面で読む PDF に組み、ページの画像にする。`❤︎` と `©︎` と `😀︎` がカラーで見え、それぞれに G08139 が一つずつ出て、G08129 が出ないことを確かめる。
  - A2 は、ktav 1.0.0-rc7 以降で作る二つの合成フォントで確かめる。どちらも六つの文字種に和文の書体を当て、`emoji` に Noto Color Emoji（CBDT）か COLRv1 版を当てる。それぞれを `[fonts.body]` の `ja` と `unicode-fonts` の `{ match = ["emoji"] }` に当て、横組みと縦組みで組む。確かめることは次のとおりである。
    - 絵文字がカラーで見え、和文が合成フォントの字形で見える。
    - G08100 と G08129 が出ず、G08139 が U+FE0E の段落にだけ出る。
    - `©︎` と `©️` が文字の字形とカラーの字形に分かれる。
    - `golem preflight` の PDF/X-4 の検査を通る。
  - 手元で合成フォントを作れないとき（ktav のカタログの取得に 9 GB を超える空きが要る）は、Aleph の側で同じ手順で作った合成フォントを受け取って確かめる。
  - U+FE0E の描き方、G08139、輪郭のテーブルを持たないフォントの空のグリフ、A3 の PDF/X-4 の検査は、golem-font と golem-driver のテストが確かめる。
- **PDF のビットマップの絵文字の見え方**：[root ADR 0594](adr/0594-draw-bitmap-emoji-in-pdf.md) の次の三つが残っている。0594 は、この確かめを終えるまで `accepted-pending` のままとする。
  - A1 のうち色の見え方：Noto Serif JP の原稿に単体の絵文字と修飾子付きの絵文字、ZWJ の並びと旗の絵文字を混ぜ、Noto Color Emoji で PDF と閲覧用 PDF に組み、カラーで見えることを目で確かめる。
  - A2：sbix の fixture で、横組みと縦組みの画像の位置と、画像の透明な部分が保たれることを目で確かめる。
  - A3 の後半：同じ入力の PDF を macOS と Linux で比べる。
  - G08100 が出ないこと、文字のコピー、画像の選び方と再利用、PDF/X-4 の検査は、golem-driver のテストが確かめる。fixture は golem-driver のテストのデータ `modules/golem-driver/test/fixtures/colour-fonts/` のフォントで組む。
- **平坦化した絵文字のカラーグリフの Acrobat での確かめ**：[root ADR 0644](adr/0644-fit-colour-glyphs-to-one-em-and-flatten-them-for-print.md) の A3（`color-glyphs = "flatten"` で組んだ PDF を Acrobat の PDF/X-4 と PDF/X-1a のプリフライトにかけ、絵文字のカラーグリフについて、デバイスに依存しない色と透明の指摘が無いことを確かめる）が残っている。0644 は、この確かめを終えるまで `accepted-pending` のままとする。
- **輪郭に沿う回り込みの見本**：[root ADR 0464](adr/0464-wrap-text-along-figure-outlines.md) の A1（円と星形の輪郭の図版を回り込ませた見本を PDF で組み、本文が輪郭から `wrap-gap` 離れて沿っていることを目で確かめる）が残っている。見本は、golem-driver のテストのデータ `examples/driver/specimens/outlines/` であり、フォントを写してから `golem build` で組む。
- **テキストフレームの続きの試し組み**：[root ADR 0674](adr/0674-frame-overflow-severity.md) の A1（幅の違う三つのフレームを `[frame-links]` でつなぎ、同じ段落の続きと、最後に残った最初の字の位置を、Aleph の試し組みから確かめる）が残っている。Golem の側は、`golem build --target pdf --profile dev --snapshot-stdin` の G07139 の事実（通ったフレーム、そのページと外接矩形、残った最初の字と最後の字のバイト区間）と、事実の `revision` で応える。golem-driver の `root_adr0674_a1_facts` と golem-cli の `root_adr0674_a1_help` が、その値を確かめる。
- **閉じたパスのテキストフレームの見本**：[root ADR 0437](adr/0437-paths-and-the-box-model.md) の A1（円と星形の閉じたパスのテキストフレームを持つ見本を組み、文字が形の内側に置かれていることを PDF で目で確かめる）が残っている。見本は、見た目の回帰テストの入力 `specimens-frames` の 3 ページ目（マスターページ `shapes` の円と星形のフレーム）である。
- **テキストフレームの見本**：[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md) の A1（扉の飾りの文と回り込むフレーム（マスターページが置くフレーム）と、章の引用（`@frame`）を持つ見本を組み、フレームの位置と本文の回り込みを PDF で目で確かめる）が残っている。見本は、見た目の回帰テストの入力 `specimens-frames` の 1 ページ目と 2 ページ目である。
- **履歴書の見本**：[root ADR 0525](adr/0525-shapes-paths-and-line-styles-in-the-layout-ir.md) の A1（JIS の様式と厚生労働省の様式の履歴書を、写真の欄のあるものと無いものの 4 つ組み、線が様式の位置に引かれ、文字と写真が欄の中に収まっていることを PDF で目で確かめる）と、[root ADR 0530](adr/0530-master-pages-from-manuscripts-and-based-on-masters.md) の A1（一枚目と二枚目で違うマスターページを使う履歴書の見本を PDF で開き、各ページに正しい線とフレームが置かれていることを目で確かめる）が残っている。見本は [samples/resumes/](../samples/resumes/README.md) の四つの原稿で、組み方は見本の README にある。写真の欄の画像のフレーム（[root ADR 0527](adr/0527-images-as-the-content-of-frames.md)）、原稿の `@master` と `based-on` で分けたマスターページ、内容の変数（[root ADR 0531](adr/0531-content-variables-declared-by-set.md)）を使う。マスターページは柱とノンブルを持たないので、0530 の A1 では柱の確かめは無い。確かめるときは、学歴と職歴の行が罫の中に収まり、年と月の字が欄の罫にそろっていること、一枚目の表の行がすべて埋まってから二枚目に流れることも見る。0525 と 0530 は、この確かめを終えるまで `accepted-pending`（0525 は `superseded-pending`）のままとする。
- **画像のフレームの InDesign との照合と見本**：[root ADR 0527](adr/0527-images-as-the-content-of-frames.md) の A1（ADR の「InDesign の挙動（未確認）」の各項、つまり合わせ方を使わずに置いたときの 100% と左上のそろえ、基準点の既定が中央であること、四つの合わせ方の大きさ、解像度の無い JPEG を 72 ppi とすること、線が画像の上に重なることを InDesign で確かめ、違いがあれば修正する ADR を書く）と A2（写真の欄のある履歴書の見本を PDF で開き、写真が欄の中に選んだ合わせ方で置かれていることを目で確かめる）が残っている。A2 の見本は、上の履歴書の見本と同じものである。0527 は、この確かめを終えるまで、実装を終えた状態（ステータスの `superseded`）にしない。
- **回り込むフレームのまわりのブロックの見本**：[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md) の A1（回り込むフレームと、表、コードブロック、図版、回り込む図版の脇の段落、見出しを持つ見本を組み、どれもフレームと重ならないことと、送った後の空きが組版として不自然でないことを PDF で目で確かめる）が残っている。見本は、見た目の回帰テストの入力 `specimens-frames` の 4 ページ目から 9 ページ目（`chapters/03-blocks.gm`。表、コードブロック、見出し、図版、フレームと反対の側の回り込む図版、同じ側の回り込む図版の順）である。
- **全参照を対象にする改名計画の公開バイナリでの確かめ**：[root ADR 0687](adr/0687-version-complete-workspace-rename-plans.md) の A1（公開する Golem の実行ファイルを Aleph のワークスペースに接続し、二つのプロジェクトにまたがる章と画像の改名で、初期化で契約版 `2` を照合してから、通常リンク、画像参照、Wiki リンク、gm、manifest、plot のすべての編集を受け取れることを確かめる）が残っている。この確かめには、版 `2` を含むリリースの実行ファイルが要る。golem-lsp のテストは、同じ組み合わせを手元のビルドで確かめる。0687 は、この確かめを終えるまで `accepted-pending` のままとする。
- **エディタ向けの構文の定義の読み込み**：`tools/editors/README.md` の読み込ませ方のうち、Visual Studio Code の手順（手元の拡張機能の `package.json` を VS Code が読むこと）を、実際のエディタで確かめていない。文法そのものは、VS Code と同じ `vscode-textmate` で読む `vscode-tmgrammar-test` が、CI の `editors` ジョブで確かめている。Neovim の手順のうち nvim-treesitter を使わないものは CI の `editors-lsp` ジョブが、Helix の手順は `editors` ジョブが確かめる。nvim-treesitter で GitHub から入れる手順は、Neovim 0.12.6 と nvim-treesitter の main ブランチの `e289100` で、ヘッドレスで確かめた（[docs/adr/0170](adr/0170-emet-editor-support.md)、[docs/adr/0171](adr/0171-neovim-setup-from-github-and-emet-lsp.md)、[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
- **Markdown の表示**：[root ADR 0606](adr/0606-markdown-output-target.md) の A1（complex-horizontal の見本を `--target markdown` で Markdown にし、GitHub の Markdown の表示で、見出し、リスト、表、コード、脚注、ルビ、画像が崩れないことを目で確かめる）。ファイルの数とパス、文字とコードの読み直し、要素の種類、バイト列の決定性は、golem-markdown と golem-driver のテストが確かめる。
- **Markdown の取り込みと Aleph の照合**：[root ADR 0607](adr/0607-import-markdown-as-golem-source.md) の A1（Aleph の `src-tauri/src/mdgm/parity.json` の Markdown を `golem import markdown` で変換し、`golem check` で構文の段階（G01）の diagnostics が出ないことを確かめ、結果を Aleph の期待と並べて、違いが ADR のとおりであることを目で確かめる）。G01 の diagnostics が出ないこと、文字と要素の数が保たれること、変換の表の diagnostics、決定性は golem-markdown と golem-cli のテストが確かめる。[root ADR 0606](adr/0606-markdown-output-target.md) の Markdown との往復は、[root ADR 0619](adr/0619-drop-the-markdown-round-trip-of-adr-0607.md) で確かめないことにした。
- **本体表紙とブックカバーの PDF の照合**：[root ADR 0697](adr/0697-build-book-covers-and-dust-jackets.md) の A2 と A3 が残っている。0697 は、この確かめを終えるまで `accepted-pending` のままとする。
  - A2 は、`golem cover` で出力した PDF を qpdf の構造検査にかけ、パネルの境界の両側に既知の色を置いた絵柄をページの画像にして、物理寸法、ページボックスの関係、絵柄の位置を確かめる。
  - A3 は、shem で仕上がりの範囲と塗り足しを見比べ、グロス PP とマット PP を切り替えた前後で製版データが一致することを確かめる。shem の側の機能は、[shem への実装依頼案](coordination/shem-cover-finishing-prompt.md) にあり、まだ実装されていない。
  - 背幅、パネルの並び、ページボックスの検証、PP の種類によらない PDF のバイト列と `finishing.json` の照合は、golem-cli のテストが確かめる。
- **画面で読む PDF の見え方**：`pdf-screen` で組んだマニュアルを Acrobat Reader と macOS のプレビューで開き、リンクが押せること、`[figures]` の `color` で置き換えた PDF の図版を除いて色が HTML の出力と同じに見えること、塗り足しとトンボが無いことを、手で確かめていない。版、ページの寸法、リンクの注釈、色の値、図版の色は、golem-pdf と golem-driver のテストが確かめる（[root ADR 0431](adr/0431-plain-pdf-1-7-target.md) の A1、[root ADR 0445](adr/0445-keep-the-cmyk-recoloring-of-pdf-figures-in-pdf-screen.md)）。
- **CIDSystemInfo と異体字**（v1.0.0 のリリースで確かめる）：Adobe-Japan1 の ROS を持つ実際のフォント（小塚明朝 Pr6N など）で組んだ PDF を Acrobat のプリフライトにかけ、IVS の異体字が出ることと、InDesign の書き出しと同じであることを確かめていない。リポジトリにそうしたフォントがないためである（[golem-pdf ADR 0006](golem-pdf/adr/0006-cid-system-info.md)）。フォントの `ROS` が `CIDSystemInfo` に写ることは、`ROS` を Adobe-Japan1-7 に書き換えた Source Han Sans のサブセットで、golem-font と golem-driver のテストが確かめる（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
- **プリフライトと商用のプリフライトの差**（v1.0.0 のリリースで確かめる）：Golem の G09014 が出なかった PDF を Acrobat のプリフライト（PDF/X-4 の適合の検査）にかけ、Acrobat が PDF/X-4 の誤りを報告しないことは確かめた（[2026-12-08 の記録](audits/2026-12-08-acrobat-manual-checks.md)）。同じ条件の文書を InDesign のプリフライトにかけ、同じ種類の問題が両方で出るかも確かめていない（[golem-cli ADR 0006](golem-cli/adr/0006-preflight.md)）。
- **トンボのレジストレーションの色**（v1.0.0 のリリースで確かめる）：トンボを付けた PDF を Acrobat のプリフライトとインキの総量の検査にかけ、指摘が出ないことは確かめた（[2026-12-08 の記録](audits/2026-12-08-acrobat-manual-checks.md)）。インキの総量の検査は、どのプロファイルもトンボを検査の範囲の外として扱う。InDesign の書き出しと同じ形であることは確かめていない。トンボが全版に出ることと本文に特色が混ざらないことは、golem-driver のテストが内容のストリームの色で確かめる（[golem-pdf ADR 0007](golem-pdf/adr/0007-registration-crop-marks.md)、[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。
- **縦組みのダッシュ**：縦組みの HTML のダッシュの向きは、`browser.yml` が Chromium と Safari で確かめる（[docs/adr/0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)）。PDF の見た目は見た目の回帰テストの見本（`specimens-vertical`）で見て受け入れ、InDesign との比べ合わせは v1.0.0 の「Adobe の製品で確かめる見た目」に移した（[golem-driver ADR 0015](golem-driver/adr/0015-vertical-dashes.md)、[docs/adr/0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)）。
- **リストの字下げ**：入れ子のリストと 10 項目を超える番号付きリストを、横組みと縦組みの EPUB にして目で見ていない。PDF の見た目は見た目の回帰テストの見本（`specimens-horizontal` と `specimens-vertical`）で見て受け入れ、10 番目からの項目の本文の行頭は golem-driver のテストが確かめる。決定性の検査の蟹工船とテンペストの出力は、`scripts/determinism/hashes.txt` が守る（[golem-driver ADR 0013](golem-driver/adr/0013-list-indents.md)、[docs/adr/0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)）。
- **コマンドの中の空白の semantic tokens の見え方**：Ghostty の Neovim の本人のテーマで、コマンドと式の中の空白（型は `operator`）に背景や下線が出ないことを、目で確かめていない。既定の色の組で、その位置の強調のグループが背景も下線も持たないことは、CI の `editors-lsp` ジョブが確かめる。本人のテーマの強調のグループは、手元で `NVIM_APPNAME=<設定の名前> GOLEM=<golem> NVIM=nvim sh tools/editors/nvim/test.sh --theme` を走らせて確かめられる。`--theme` は `--clean` を外し、その設定と色の組で空白のテストだけを走らせる。端末の上での色の見え方は、このテストでは確かめない（[golem-lsp ADR 0008](golem-lsp/adr/0008-semantic-tokens-for-whitespace-and-remaining-punctuation.md)、[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。
- **コードブロックの見え方**：コードブロックの EPUB を読書環境で開き、`pre` と `code` の見え方を目で確かめていない。HTML の `pre` と `code` の `white-space` と書体は `browser.yml` が Chromium と Safari で確かめ、背景の色の版とコードの書体の埋め込みは golem-driver のテストと `golem preflight` が確かめる（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)、[docs/adr/0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)、[golem-driver ADR 0017](golem-driver/adr/0017-pdf-code-blocks.md)）。
- **技術書のコードブロックの見え方**：行番号、キャプション、強調、注釈の印を付けたコードブロックを PDF と HTML で開き、技術書として読める見た目であることを目で確かめていない。HTML で行番号と差分の印が選択とコピーに含まれないことは、`browser.yml` が Chromium と Safari で確かめる（[docs/adr/0234](adr/0234-check-html-and-golem-wasm-in-a-pinned-headless-chromium.md)、[golem-driver ADR 0023](golem-driver/adr/0023-code-block-book-features.md)）。
- **キャプションと傍注の字下げと空きの EPUB での見え方**：[root ADR 0506](adr/0506-caption-and-sidenote-paragraphs-in-html-and-epub.md) の A1（字下げと `space-between` を書いた `caption` と、字下げを書いた `sidenote` の見本を EPUB にし、Apple Books と Kindle Previewer で開き、キャプションと傍注の字下げと、キャプションの段落のあいだの空きを、メンテナーが目で確かめる）が残っている。自動のテストは、CSS の規則と段落の要素の数と字の列だけを確かめる。
- **本文の中のコードの改行の印の刷り**：既定の改行の印は、コードの字の大きさの 1/20 の太さの線を、コードの色の半分の網で描く（13Q で 0.16mm、11Q で 0.14mm）。オフセットの印刷で、網点のために線が途切れて見えないかを、刷って確かめていない。画面と PNG では、二つのマニュアルを組んで目で見た（[golem-layout ADR 0042](golem-layout/adr/0042-draw-the-wrap-mark-of-inline-code-small-and-light.md)）。途切れて見えれば、線の太さか色の比を改める ADR を作る。
- **マニュアルの中の InDesign の記述**（v1.0.0 のリリースで確かめる）：利用者向けのマニュアルの InDesign との対応と比較の記述（「はじめに」と付録 E）を、InDesign に詳しい人が確かめていない（[docs/adr/0024](adr/0024-manual-audiences-and-policy.md)）。
- **shem が描く画像と図版**：画像と図版のある見た目の回帰テストの入力（`figures`、`complex-vertical`、`complex-horizontal`、`specimens-horizontal`、`specimens-vertical`）を shem と pdftoppm で描いて並べ、色、透過、向き、切り抜きが合うことを目で確かめていない。shem の描いた結果が正しいことは、shem 自身のテストでも見た目の回帰テストでも示せない（[docs/adr/0294](adr/0294-draw-images-and-figures-in-the-visual-regression-test.md)）。shem は ICC のプロファイルを使わないので、色は近ければよい。

- **v0.1.0-rc4 のリリースの前のマニュアルの目視**：rc3 の作業でマニュアルを直した箇所を、組んだ PDF と HTML で目で確かめていない。v0.1.0-rc3 のリリース（2026-10-24）までに見られなかったので、メンテナーが v0.1.0-rc4 のリリースの前にまとめて確かめる（[docs/adr/0233](adr/0233-add-the-specimens-of-the-visual-checks-to-the-visual-regression-test.md)）。
  - 行番号を付けたコードブロック。利用者のマニュアルの第 1 章の『高野聖』の原稿で、本文の「11 行目と 20 行目」が行番号と合っていること。第 4 章、第 5 章、第 8 章、開発者のマニュアルの `.wat`、チャネルの例、関数の型の一覧、ADR の雛形も見ること。
  - 利用者のマニュアルの第 3 章で、行アキの上限（G04011、[docs/adr 0047](adr/0047-blank-line-limit.md)）、回した図版を待つあいだの改段と白ページ、「数と式」に足した散文スロットの段落と、付録 E の G04011 の項。
  - 開発者のマニュアルのチャネルの図（`channels` と `channels-example`）のラベル（[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)）。
  - G08014 の言い換え（「動的なコンテンツ」）が入った箇所。
  - 開発者のマニュアルの 22 ページのコードの空白と前後の空き、利用者のマニュアルの 285 ページの参照の 11、12、14。
  - マニュアルの付録の注（[golem-driver ADR 0018](golem-driver/adr/0018-footnote-marks-and-numbers.md)）。
- **EPUB の読書環境での見え方**：別のファイルの参考文献への引用のリンク、ナビゲーション文書の深さ、プラグインの独自のチャネルを使った EPUB を、ブラウザと読書環境で開いて見え方を確かめていない。三つを含む fixture の `epub-forms` は、CI が epubcheck にかける（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)、[golem-html ADR 0003](golem-html/adr/0003-cite-links-across-files.md)、[golem-epub ADR 0002](golem-epub/adr/0002-nav-and-toc-depth.md)、[golem-doc ADR 0007](golem-doc/adr/0007-plugin-channel-lists.md)）。
- **タグ付き PDF の読み上げ**：タグ付き PDF を、macOS の VoiceOver と Acrobat Reader、Windows の NVDA と Acrobat Reader で読み、縦組みの本文、ルビ（親文字の後に読み）、注（印の直後に注の本文）の読む順と、図版の代替テキストが読まれることを確かめていない。veraPDF が調べるのは PDF/UA-1 のうち自動で調べられる要件だけである（[docs/adr/0183](adr/0183-tagged-pdf-and-pdf-a.md)）。
- **PDF のリンクの注釈**（v1.0.0 のリリースで確かめる）：リンクを含む横組みと縦組みの PDF を、Acrobat Reader と macOS のプレビューで開き、リンクの矩形をクリックして URL が開くことを確かめていない。文書の中のリンクとしおり（[docs/adr/0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）も、横組みと縦組みの `conformance` の fixture の PDF を Acrobat Reader と macOS のプレビューで開き、しおりのパネルが開いて最上位の項目だけが並ぶこと、しおりと各種のリンクをクリックして行先の行がウィンドウの上端に来ることを確かめていない。Poppler の `pdfinfo -url` がリンクの注釈の URL とページを読むことは、golem-driver のテストが確かめる（[docs/adr/0232](adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)）。ISO 15930-7:2010（PDF/X-4）の本文で、注釈と URI のアクションを禁じる規定がないことも確かめていない。この照合は、v1.0.0 のタグの前にメンテナーが行い、`docs/audits/` に記録する（[docs/adr/0221](adr/0221-check-iso-15930-7-for-link-annotations-before-rc4.md)、[docs/adr/0226](adr/0226-move-the-iso-15930-7-check-to-before-v1.md)）。禁じる規定があれば、`[color] intent` のある本にリンクを書く扱いを改める ADR を作る（[docs/adr/0182](adr/0182-external-links.md)）。
- **CI のキャッシュの量**：`caches` ジョブを入れた後、`main` の 24 時間後と 7 日後（2026-11-15 ごろ）にキャッシュの量が 10 GB を下回り、プルリクエストのキャッシュが消えていることを確かめていない（[docs/adr/0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) の I5）。結果は `docs/ci-timings/2026-11-08-ci-caches-under-the-limit.md` とは別の記録として `docs/ci-timings/` に書き、項目を外す。所要時間の数え直しは、`verapdf` を臨界経路から外した後の記録で代える（[docs/adr/0244](adr/0244-take-verapdf-off-the-critical-path-of-ci.md)）。
- **リリースノートのプロンプトの大きさ**：プロンプトの ADR を題名とステータスの行に絞り、プルリクエストの本文を 4000 バイトで切った後のリリースで、ジョブ `notes` のログのプロンプトのバイト数と、AI のノートが `check-notes.sh` を通ったことを確かめていない。v0.1.0-rc3 から v0.1.0-rc4 までの範囲では、手元で組んだプロンプトは 885692 バイトだった。次のリリースの `notes` のログか、タグの前に `workflow_dispatch` で動かした `release.yml` のログで確かめ、項目を外す（[docs/adr/0246](adr/0246-bound-the-prompt-of-the-release-notes.md)）。
- **縦中横とルビの中の字間の見本**：[root ADR 0507](adr/0507-tracking-inside-tate-chu-yoko-and-ruby.md) の A1（縦中横と、モノルビ、グループルビ、熟語ルビに中の字間を書いた見本を PDF で組み、字間が指定のとおり空くことを、メンテナーが目で確かめる）が残っている。見本は、`[composition.ruby]` の `base-tracking`、`reading-style` の文字スタイルの `tracking`、`[composition.tate-chu-yoko]` の `tracking` を書いた縦組みの本で組む。
- **debug の RTS の見張りのスイートの毎晩の一回目**：[root ADR 0523](adr/0523-run-the-debug-rts-suites-only-at-night.md) の A1（マージの後の `debug-rts-nightly.yml` の一回目で、見張りのスイートが debug の RTS でリンクされ、すべて通ること、止まりが起きたときはスレッドの一覧が成果物に残ることを、実行の記録で確かめる）が残っている。この A1 は [root ADR 0520](adr/0520-dump-every-thread-when-the-watchdog-fires-in-ci.md) の A1 を置き換える。確かめるまで、0520 は `superseded-pending`、0523 は `accepted-pending` のままとする。
- **フォントの外部承認に対応した最初のリリースと Aleph での受けいれ**（未実装）：[root ADR 0593](adr/0593-distribute-font-approval-cli.md) のリリースと、A1 から A3 の受けいれ条件と、I3 の旧版での確認が残っている。外部承認を含むコミットからタグを打ってリリースを作り、README の「Aleph のフォントの外部承認」の節にそのタグを記録する。そのアーカイブの `golem` を `~/.local/bin/golem` に置き、macOS の Aleph の本番版で次を確かめ、結果を `docs/audits/` に記録する。記録には、Golem のリリースのタグ、Golem の実行ファイルの SHA-256、Aleph のバージョンを書く。
  - A1：許可したフォントで PDF、HTML、EPUB を生成して公開できる。PDF の埋め込みフォント、HTML の同梱ファイル、展開した EPUB の同梱ファイルを確かめる。
  - A2：フォントを選択不可にすると、Aleph が停止し、既存の三形式を保つ。ビルドの前後で公開先のファイルの一覧と全ファイルの SHA-256 を比べる。
  - A3：計画通知を受け取った後、承認応答を返す前に、フォントを同じパスの別のバイト列に差し替えると、Aleph が停止し、既存の三形式を保つ。A2 と同じく比べる。
  - I3 の旧版での確認：外部承認のない旧版の `golem` と、互換性のない応答でも、公開先が変わらない。
- **顔文字、AA、絵文字の短縮名の見本**：[root ADR 0602](adr/0602-kaomoji-ascii-art-and-emoji-shortcodes-in-emet.md) の A1（`extensions/` の `kaomoji`、`aa`、`emoji` を使う横組みと縦組みの見本を PDF と HTML に組み、顔文字が途中で分かれず一つの書体で組まれていること、縦組みで顔文字が横に倒れていること、AA が折り返されずに置く場所に収まっていること、短縮名が絵文字になっていることを目で確かめる）が残っている。見本はまだ無いので、確かめるときに作る。
- **ICC の登録簿の参照名の確かめ**：台帳の `icc-registry-names.tsv` の参照名（`JC200103`、`FOGRA39`、`CGATS TR 001`）が登録簿にあることを、メンテナーがブラウザで登録簿のページ（https://registry.color.org/cmyk-registry/）を見て確かめ、日付を表と `docs/audits/` に書く。ICC の利用規約が自動の道具での取得を禁じているので、エージェントは確かめない（[golem-pdf ADR 0021](golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md) の A1）。
- **組み込みのコマンドを同梱の Emet に書き換える最初のプルリクエスト**：[root ADR 0611](adr/0611-rewrite-built-in-commands-only-as-bundled-emet.md) の A1（v1.x の「基礎の IR と、組み込みの命令の Emet への移行」で最初にコマンドを書き換えるプルリクエストで、I1 の比較のテストが、書き換えの前のコミットで作った期待の値と一致することを確かめる）が残っている。期待の値は、golem-driver のテスト `BundledGoldenSpec` の golden（`test/golden/adr-0611-i1-*.txt`）で、`examples/driver/bundled/` と `modules/golem-driver/test/fixtures/bundled-diagnostics/` から作った。
- **本の設定を読む要求 `setting` の文書**：[root ADR 0614](adr/0614-add-the-setting-requirement-and-keep-variables-out-of-emet.md) の A3（仕様書、golem-emet の仕様書、diagnostic の一覧、マニュアルが `setting`、`Setting`、E05111 を書き、ロードマップの二つの未決事項が消えていることを、メンテナーが文書の差分を読んで確かめる）が残っている。A1、A2 と不変条件は、golem-emet、golem-driver、golem-lsp のテストが確かめる。
- **入れ子のかぎ括弧の小かぎ**：[root ADR 0632](adr/0632-set-nested-kagi-brackets-in-short-glyphs.md) の A1（`[composition]` に `nested-kagi = "short"` を書いた横組みと縦組みの PDF を画像にして、入れ子のかぎ括弧が外のかぎ括弧より短い画で描かれていることを目で確かめる）が残っている。見本は無いので、Adobe-Japan1-4 以降の CID キーのフォント（凸版文久明朝 Pr6N など）で確かめるときに作る。I1 から I6 は、golem-layout と golem-driver のテストが確かめる。
- **`[q]` の引用符の見本**：[root ADR 0631](adr/0631-enclose-prose-in-quotation-marks-with-an-inline-command.md) の A1（日本語の本で `[q: 東京]`、`[q "❝❞": 東京]`、`[q "〝〟": 東京]` を組み、引用符と前後の字の空きが括弧として組まれていることを、メンテナーがページの画像で目で確かめる）が残っている。実装のときに、入れ子の `[q]`、`[lang en: [q: Tokyo]]`、`[q "🙶🙷": 東京]` を加えた縦組みと横組みの見本を組んでページの画像にしたが、メンテナーの確かめはまだである。
- **表のセルの結合の見本**：[root ADR 0636](adr/0636-join-table-cells-and-break-lines-in-cells.md) の A3（JIS の様式例の履歴書の個人の欄を、結合したセルと、ラベルと値のあいだの縦の罫を引いた表で組み、メンテナーがページの画像で、領域の中に罫が引かれず、中身が領域の左上にそろっていることを目で確かめる）が残っている。
- **仮名の濁点の見本**：[root ADR 0673](adr/0673-kana-dakuten.md) の A1（縦横のゲラと本組で任意の仮名に濁点が付き、PDF から対応する文字列を抽出できることを、メンテナーが目で確かめる）が残っている。見本は `examples/driver/specimens/dakuten/horizontal/` と `vertical/` の二冊で、本文の書体が合成するか位置を合わせる字と、文字スタイル `substitute` の書体（golem-font のテストの Source Han Sans の部分集合）が代用の濁点を重ねる `ャ` を並べる。フォントを写してから `golem build` で組む。文字列の抽出は golem-driver のテスト `root_adr0673_a1_extract` が確かめるので、目で確かめるのは濁点の位置と大きさである。確かめるまで、0673 は `accepted-pending` のままとする。
- **引用の版面と抽出文字**：[root ADR 0696](adr/0696-typeset-quoted-and-fenced-prose.md) の A2（出典を省いた複数段落の引用を横組みと縦組みの PDF に出し、版面をまたぐ場合の配置と、PDF から抽出した文字を、メンテナーが照合する）が残っている。引用の段落は通常の段落と同じ行分割と改ページで組み、タグ付き PDF では `BlockQuote` の中の `P` になる。
- **PDF/X-4 の判定の決定に合わせた出力の Acrobat での確かめ**：[golem-pdf ADR 0019](golem-pdf/adr/0019-meet-the-pdf-x-4-readings-of-0017-in-golem-output.md) の A1（[acrobat-x4-probes/](golem-pdf/research/acrobat-x4-probes/) の x4-ss4、x4-georgia、x4-tag に当たる三つの出力を、名前キーの CFF を CID キーに直し、幅をちょうどの値で書くようにした後の Golem で組み直し、Acrobat の「PDF/X-4 への準拠を確認」にかけて、どれもエラーが 0 件であることを確かめる）が残っている。x4-georgia と x4-tag の PDF はリポジトリに無いので、組み直した入力（プロジェクトとフォント）も記録に書く。結果は `docs/audits/` に記録する。この確かめを終えるまで、ADR は `accepted-pending` のままにする。
- **Aleph のパネルで保存した禁則の集合**：[root ADR 0675](adr/0675-custom-kinsoku.md) の A1（Aleph のパネルで禁則の集合を保存し、読み込み直したときと PDF の行分割に同じように反映されることを、メンテナーが Aleph の画面と PDF で確かめる）が残っている。Golem の側は、`golem kinsoku --schema 2` の結果と組版の分割の候補が一致することを `root_adr0675_a1_panel` が確かめる。

## 未決事項

次の事項が決まっていない。
v1 より後のバージョンのための事項には、そのバージョンを書く。
決めたら、仕様書か ADR に書き、この一覧から消す。

### v1.0.0 の ADR レビューで残った判断

以下は、レビューで個別の結論が出ていない設計上の選択である。
各 ADR に書いた方式を出発点とし、変更を決めた場合は、その ADR の状態に従って決定を記録する。


- **換算ページ数と実際の折り返し**：換算に使う 1 行文字数と 1 ページ行数を任意に指定できること、本文をマスターフレームに限定することは決まった。換算時に実際の版面の折り返しを引き継ぐかは未決である。現案は段落と明示改行を保ち、指定した字数で折り返し直す。[Golem ADR 0355](adr/0355-manuscript-statistics.md)

### その他の未決事項

- **golem-cli-test の時間のばらつき**：2026-12-15 に、[root ADR 0685](adr/0685-read-manuscripts-with-crlf.md) のプルリクエストの CI で、golem-cli-test が 85 秒かかり、`scripts/ci/suite-limits.tsv` の上限を超えた。同じ変更の次の実行では通った。性能の後退か実行機のばらつきかを調べ、[root ADR 0292](adr/0292-limit-the-time-of-each-test-suite-by-the-median-of-main.md) と [root ADR 0532](adr/0532-limit-suite-times-by-architecture-and-cloud.md) に従って上限を見直すかを決める。
- **読みの一部の字の圏点**：旧記法では、読みの一部の字にだけ圏点を付けられた（`[ruby: 東|[kenten: と]う]`）。読みを一つの位置引数に書く記法（[root ADR 0511](adr/0511-ruby-with-one-reading-and-index-levels-by-name.md)）では書けず、`golem fmt` もこの旧記法を書き換えない。書けなくしてよいか、書く方法を足すかを決める。

- **参考文献を並べ替えた後の番号**：一覧の `sort` を著者順などにしたとき、引用順で振った番号を保持するか、並べ替えた一覧の順に振り直すかを明文化する。現在の実装は、引用順の番号を保って並べ替える。[golem-doc ADR 0008](golem-doc/adr/0008-multiple-index-and-bibliography.md) と [root ADR 0470](adr/0470-bibliography-styles-by-name-and-by-declaration.md) の対応を確認する。

- **PDF のルビ内の注の配置**：親文字の中の注の印を置く位置と、読みの範囲や幅との関係が未決である。印をルビの外へ移すか、ルビを分割するかも決めていない。[root ADR 0482](adr/0482-fix-note-loss-as-a-default-output-compatibility-exception.md) の対象から分け、後の ADR で決める。
- **テキストフレームの実装で ADR に無かった判断**：[root ADR 0438](adr/0438-place-text-frames-anywhere-on-a-page.md) の実装で、ADR に書いていない次の扱いを決めた。メンテナーが、そのまま認めるか、ADR で直すかを決める。
  - `@frame` の中の段落の注を、PDF に置かない。
  - 同じページに同じフレームが二つあるとき（G07140）は、どちらも置かない。
  - フレームの中では、段落スタイルの字下げを使わない。
  - フレームの線を、タグを付けない装飾（アーティファクト）として描く。
  - ADR の表に無い diagnostics を足した。`@frame` の書き方の誤りは G02255 と G02256 にした。フレームのまわりの行を短くする計算が収まらないときは G07141 にした。
- **回り込むフレームのまわりのブロックの実装で ADR に無かった判断**：[root ADR 0456](adr/0456-keep-every-block-off-around-frames.md) の実装で、ADR に書いていない次の扱いを決めた。メンテナーが、そのまま認めるか、ADR で直すかを決める。
  - 「フレームが無ければその段に収まる」かは、ブロックの全体ではなく、分けられない最小の部分（図版の全体、表の見出しの行と最初の行、コードブロックの最初の部分）で判断する。長い表は段の区切りで分けて置けるからである。
  - 図版の行の方向の範囲は、キャプションのある回り込まない図版では段の幅とし、キャプションの無い図版と回り込む図版では画像の幅とする。キャプションの行の長さを、ページ分割の前に求めないためである。
  - 格子に揃える版面の置けない範囲は、版面の格子の文字の大きさの仮想ボディがフレームと重なる格子の行とし、表の文字の大きさは使わない。
  - 段の区切りで繰り返した表の見出しの行が、次の段でフレームと重なるときも、見出しの行と次の行をフレームの後から置く。置けなければ、段の始まりに置く。
  - G07142 になった回り込む図版の脇の段落は、段の行長で組み直さず、除外の幅で短くした行のまま置く。G07142 で PDF は書かないので、組み直しても出力に現れないからである。
  - ページ、見開きの保持（`keep-parts`）の中の表は、送らない。保持の中の表は別の組み方で置くからである。
- **名前を並べる `@import` で残った扱い**：[root ADR 0451](adr/0451-import-listed-names-without-a-namespace.md) の実装で、次のことが残った。
  - 言語サーバーには `@set` の変数の名前を変える機能が無い。そのため、ADR の名前の変更は、取り込んだ関数にだけ当てはまる。
  - プロジェクトの外で評価するとき、並べた変数のファイルが評価の文脈に無いと G02276 になる。この場合の扱いを ADR は決めていない。
- **奥付の多言語化と日本語の例外**：版と刷、日付、発行履歴の表記について、日本語の例外と他言語の奥付の実例を集め、書式で必要な条件分岐と数の表記を検討する。
- **パスの描画の予算**：[root ADR 0439](adr/0439-benchmark-path-drawing.md) は、パスの描画のベンチマークの予算の値を決めなかった。[最初の記録](benchmarks/2026-11-26-path-drawing.md) を見て、値と比べるマシンを別の ADR で決め、`docs/budgets.md` に写す。
- **画像フレームの導入時期**：InDesign のように画像と画像を収めるフレームを別々に扱う方式へ移行するかを検討する。時期の候補は v1.x、v2、v3 である。
- **Linux の Neovim での `silence-notices` の保存**：Neovim 0.12.6 は、`workspace/didChangeWatchedFiles` の動的な登録を macOS と Windows でだけ申し出て、Linux では申し出ない（`vim.lsp.protocol.make_client_capabilities`）。golem lsp は、ディスクの `manifest.toml` の変更をこの通知でだけ知る。この登録を申し出ないクライアントでは、`silence-notices` にコードを加えて保存しても、LSP を起動し直すまで notice が消えない（macOS の Neovim で、能力を Linux と同じにして確かめた）。CI の `editors-lsp` の notice のテストは、クライアントの能力でこの登録を申し出て確かめている。`manifest.toml` の保存（`textDocument/didSave`）でも評価し直すかが決まっていない（[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md)）。[docs/adr/0231](adr/0231-run-the-lsp-and-the-editor-grammars-in-headless-neovim-and-helix.md) の I3 は、この登録を申し出るクライアントについての性質と読む（[docs/adr/0259](adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)）。
- **PDF/X-4 の要件と規格の本文の照合**：[golem-pdf ADR 0002](golem-pdf/adr/0002-pdf-x-4.md) は、規格の本文を参照せずに要件を書き、本文と照合して差分があれば新しい ADR を作るとしたが、照合の結果を記した ADR はない。文書情報辞書と XMP の値を一致させる要件も、本文では確かめていない（[golem-pdf ADR 0005](golem-pdf/adr/0005-producer.md)）。v1 の PDF を PDF/X-4 として出すまでに、本文と照合するか、商用のプリフライトでの確認で代えるかが決まっていない。
- **裸の語の `*`**：`a*[x]` が `a*` と `[x]` の二つの引数として読まれるなど、`*` を含む裸の語の扱いに不整合がある（[golem-parser ADR 0007](golem-parser/adr/0007-grammar-label-safety.md)）。受理する言語をどう決め直すかが決まっていない。
- **和字の直後の欧文の句読点の前の空き**：行組版は、和字の直後の欧文の句読点（`.`、`,`、`:` など）の前にも和欧間の空き（四分）を入れる。ASCII の文字をすべて欧文に分類するためである。JLReq の 3.2.6 は和字と欧文のあいだに四分の空きを置くと定めるが、欧文の句読点が和字の直後に来る場合の扱いは確かめた範囲の本文では読み取れなかった。JLReq と JIS X 4051 の本文で確かめ、変えるなら別の ADR で扱う（[golem-doc ADR 0004](golem-doc/adr/0004-bibliography-formatting.md)）。
- **減らした段より大きい図版、表、コードブロック**：図版、表、コードブロック、回り込む図版は、空の段なら段の残りより大きくても置く。`@page-lines` で段の行数を減らすと、これらが段からはみ出しうる。図版は一ページの行数に収めて縮めるので（G07039）、減らした段には収まらないことがある。見出しの同じ場面は notice の G07100 で知らせるが（[golem-layout ADR 0020](golem-layout/adr/0020-heading-taller-than-column.md)）、原因ごとにコードを分けるので、これらには含めていない。実機では確かめていない。diagnostic にするのか、重大度を何にするのかが決まっていない。
- **HTML の見た目の回帰テスト**：HTML の出力を画像にして比べるテストは、rc4 から外した。ブラウザーによって見た目が変わり、手間に見合わないからである。ブラウザー上の文書のレイアウトに細かくこだわる使い手は少ないと考えられ、大きく崩れなければよい。やるかどうかと、やるならどのブラウザーで比べるかが決まっていない。
- **開いた範囲と半開きの範囲**：`@listing` の `lines` とコードブロックの `highlight` の範囲、式の言語の範囲の値は、両端を含む閉じた範囲（`1...10`）だけである（[ADR 0113](adr/0113-closed-range-literal.md)）。`..` は、端を省いた範囲（`5..`、`..5`）と終わりを含まない範囲のために予約し、今は書くと予約された記法のコード G01103 になる（[ADR 0115](adr/0115-reserved-syntax-code.md)、[root ADR 0547](adr/0547-split-audited-diagnostics-by-cause-before-v1.md)）。終わりを含むかどうかを一字の違い（`..` と `...`）で書き分けると、書き違いが黙って一行ずれた出力になる。省いた端の意味は、`lines` ではファイルの最後の行、`highlight` ではコードの最後の番号と箇所ごとに変わり、範囲の値として持つなら端のない範囲の表し方、比較、プラグインへの形も要る。`..` を使う範囲を設けるかどうかと、設けるならどの形にするかが決まっていない。
- **表のセルをインラインの記法として読むこと**：`@table` の `cells` のキーワード引数は、セルの読み方を決める引数として予約してあり、今は `text` だけを受け付け、`cells=markup` はエラー（G02084）になる（[golem-eval ADR 0004](golem-eval/adr/0004-tsv-tables.md)）。`cells=markup` は、将来セルをインラインの記法として読むための名前として決めた。実装するかと、どのバージョンで扱うかが決まっていない。
- **`tsv-table` と `@table` の上限の違い**：見本のプラグイン `tsv-table` は、TSV の大きさを 8 MiB、表のセルの合計を 50,000 個までとし、`@table` の 16 MiB とは違う（[docs/adr/0129](adr/0129-tsv-table-plugin.md)）。日本語の 16 MiB、50,000 セルの表で、一回の呼び出しの命令数の上限（約 10 億）を超えたためである。同じ TSV が `@table` では表になり、`tsv-table` ではならないことがある。上限の境界（命令数の上限をどこまで上げるか、プラグインの命令数をどこまで減らせるか）を調べ、二つの上限を揃えるかが決まっていない。
- **本の全体の大きさとメモリ**：PDF に組む表のセルの数の上限（G07108）は、表ごとに 100,000 である（[ADR 0224](adr/0224-limit-the-cells-of-a-table-set-in-pdf.md)）。上限の中の表をいくつも置いた本は、表の数に比例してメモリを使う（10 万セルの表を十個置けば、表だけで 10 GB ほどと推した。測っていない）。原稿の本文も、大きさに比例してメモリを使う（kanikosen の 204 KB で常駐 409 MB）。本の全体の表のセルの数や、本の全体のメモリに上限を置くかが決まっていない。
- **golem-emet-test を一つずつ走らせる制限を外すこと**：golem-emet-test は、aarch64 の GHC の不具合（GHC の issue [#28001](https://gitlab.haskell.org/ghc/ghc/-/issues/28001)）を避けるために、`localOption (NumThreads 1)` でテストを一つずつ走らせる（[docs/adr/0207](adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)）。GHC の 9.14.2 が ghcup に出たら、または #28001 が直った版が出たら、ADR の文脈の再現の手順（変更の前のテストのソースと、同時整形のプログラム）を aarch64 の macOS と Linux で走らせる。落ちも止まりも消えたら、`localOption (NumThreads 1)` を外す ADR を書く。どの版で直るかが決まっていない。
- **本番で .emet の構文解析が同時に走る経路**：言語サーバーは、semantic tokens の要求ごとにスレッドを立て、.emet の構文木を作る。構文解析が複数のスレッドで同時に走るので、golem-emet-test と同じ GHC の不具合に当たりうる（[docs/adr/0207](adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)）。macOS で 1,200 回の試しでは再現しなかったが、起きないとは言えない。組版の並列が .emet の評価を同時に起こすかどうかも調べていない。これらの経路がこの不具合に当たるかどうかが決まっていない。
- **golem のコードを使わない、GHC の不具合の再現**：GHC の issue #28001 の症状を、golem のコードを使わずに再現するプログラムはまだない（[docs/adr/0207](adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)）。今ある最小の再現は、golem-emet と peg-runtime を要する。上流の切り分けに使える再現を作れるかどうかが決まっていない。
- **段落と `@no-page-break` のあいだの行アキ**：段落と `@no-page-break` のあいだに行アキ（`@blank-line`）があると、段落は後を待たず、最後の行を後と同じ段に置こうとしない（[golem-layout ADR 0022](golem-layout/adr/0022-no-page-break-counts-spaces.md)）。段落の前後の空きは飛ばして後を待つので、二つの扱いが違う。仕様書はこの場合を決めていない。行アキを挟んでも後を待つかと、待つなら行アキの行を後の量に足すかが決まっていない。
- **自ら送られる図版の前の行アキ**：段に入らない図版の直前に行アキがあると、改ページは、行アキと図版の和が入る段まで進む。一段で段の行の数が 4 の版面に、1 行の段落、1 行の行アキ、3 行の図版、2 行の段落を置くと、図版は 2 ページに置かれ、1 ページの 3 行が空く。行アキと図版は同じ段にあり、どの不変条件も破らないので、[golem-layout ADR 0026](golem-layout/adr/0026-need-lines-and-blank-lines-pass-over-waiting-figures.md) は変えなかった。自ら送られる図版も待つ図版と同じに扱えば段の末尾の空きは減るが、行アキと図版のどちらが先に段を移るかという、別の規則を決めることになる。変えるかどうかが決まっていない。
- **行末に足すハイフンの伸縮**：`[composition]` の `expansion` で伸縮した行でも、行末に足すハイフンは伸縮しない比率 100 で描く（[golem-pdf ADR 0015](golem-pdf/adr/0015-scaled-glyph-run-restores-horizontal-scaling.md)）。ハイフンの字形は、伸縮した行の字より最大 2% 広い、または狭い。ハイフンを行の伸縮の率で描くかは、行分割がハイフンの幅を伸縮できる箱として数えるかを確かめて、別の ADR で決める。
- **`@need-lines` の後の見出しの並び**：改ページの Alloy のモデルのコマンド `needSpaceAllButGreedy` には、スコープ 4 で解がある。段の行の数が 4 で 2 行を使った段に、`@need-lines 2`、見出し、改丁の見出し、改丁の見出しが来ると、P7（`spaceKeeps`）は一つめの見出しをこの段に求め、`keepHeading21` は三つの見出しを同じ段に求め、3 行は残りの 2 行に入らない（[docs/golem-layout/models/README.md](golem-layout/models/README.md)、[ADR 0242](adr/0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)）。モデルの `firstPart` が見出しの最初の部分を見出しの 1 行とし、一緒に置く見出しの並びを数えないことが、モデルの誤りか、P7 と見出しの規則が両立しない組かが決まっていない。実装が同じ入力で何をするかも確かめていない。決めたら、改ページの規則の ADR で、モデルか規則と `nightly.txt` を直す。
- **GUI と Golem のあいだの通信の取り決め（v3）**：GUI（「GUI の作り方」）と Golem の本体のあいだで、何をどう受け渡すか。今の LSP を広げるのか、別の取り決めを作るのかが決まっていない。
- **描画の内容を渡す API（v3）**：GUI の canvas に、グリフのアウトラインを座標付きで渡すのか、ページの画像を渡すのか、その両方か。見た目の回帰テストで PDF を画像にする shem（[ADR 0093](adr/0093-fetch-shem-pinned-by-version-and-sha256.md)）と共有できるかも含めて決まっていない。

## 課題にしなかった事項

ADR と仕様が扱わないと決めたもので、課題として残さないものをここにまとめる。
扱う必要が出てきた場合は、新しい ADR で決め直す。

- **Emet の汎用プログラミング言語への拡張**：依存型を含め、Emet を汎用のプログラミング言語に広げることは、Golem の範囲の外とする。正式なリリースの後に、あらためて考える。
- **macOS での CI、Stack によるビルド**：決定性の検査は Linux の二つのアーキテクチャで足り、依存のバージョンは Cabal と freeze ファイルで固定できるので採らない（[root ADR 0001](adr/0001-haskell-workspace-and-ci.md)）。
- **Windows と Intel の CPU の macOS 向けの実行ファイルの配布**：Windows では WSL2 の上で Linux の静的な実行ファイルを使える。Intel の CPU の macOS は、次の macOS のバージョンで Rosetta が使えなくなるので、対応しない。どちらも配布の対象にしない（[root ADR 0004](adr/0004-binary-distribution-and-release.md)）。
- **異なるバージョンの Golem の間での出力の一致**：Golem のバージョンは入力の一部であり、バージョンが変われば出力が変わってよいので求めない（[docs/adr/0002](adr/0002-determinism.md)）。
- **決定性に反する処理の静的な検出**：決定性の規則はレビューとテストで守ると決めたので作らない（[docs/adr/0002](adr/0002-determinism.md)）。
- **リリースの運用の自動化**：リリースの自動公開、リリースで確かめる項目の自動化、監査の記録を仕組みで変更できなくすることは、公開を人が行い、確かめは繰り返しが重くなってから自動化を考え、記録は約束とレビューで守ると決めたので扱わない（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)、[docs/adr/0008](adr/0008-first-release-verification.md)、[docs/adr/0011](adr/0011-update-adr-guard-to-v0.8.0.md)）。
- **キャッシュの復元が egress の上限で失敗すること**：`actions/cache` の復元が「Failed to restore: Egress is over the account limit.」の警告で外れになり、依存をビルドし直してジョブが 15 分ほど遅くなることがある（2026-11-04 の実行 41915724203）。頻度が低く、再試行も時間切れの変更も役に立たないので、ワークフローは変えず、外れとして扱う。同じ警告が 7 日のうちに二つ以上の実行で出たら、egress を減らす方法を決める ADR を書く（[docs/adr/0167](adr/0167-leave-cache-restore-failures-as-misses.md)）。
- **CI の高速化の候補**：大きいランナー、aarch64 の `build` の省略、HarfBuzz と FreeType の切り出しや翻訳単位の分割、GHC を含むコンテナは、費用、決定性の検査、効果の見込みの理由で採らないと決めた（[docs/adr/0009](adr/0009-ci-speed.md)）。古いキャッシュを消すジョブは、後に [docs/adr/0228](adr/0228-keep-the-ci-caches-under-the-10-gb-limit.md) が採った。
- **スタイルの仕組みで作らないもの**：組み込みのスタイルを消すことと名前を変えること、`style.toml` の自動の書き換え、組み込みの文字スタイル `emphasis`、段落スタイルの `hang` のキー、原稿の先頭の全角の空白の除去と警告は、ADR が作らないと決め、`hang` は負の `first-line-indent` で表せるので扱わない（[docs/adr/0005](adr/0005-character-and-paragraph-styles.md)、[docs/adr/0006](adr/0006-paragraph-indent.md)）。
- **合成の太字と斜体の設定**：線の幅を変える設定、フォントや文字の大きさごとの値、太った分だけ送りを広げること、OS/2 テーブルから書体を選ぶことは、品質が要る本では太字や斜体の書体を役割で指定すればよいので作らない（[golem-driver ADR 0004](golem-driver/adr/0004-pdf-emphasis-and-character-styles.md)、[golem-driver ADR 0012](golem-driver/adr/0012-synthetic-bold-weight.md)）。傾きを変える設定は、v2 の「文字の斜体の角度（skew）」に移した。
- **lint の規則の設定と抑制、表記の規則**：規則は処理系が固定し、合意の取れない表記の規則は外部の校正ツールに任せると決めたので持たない（[golem-lint ADR 0001](golem-lint/adr/0001-lint-rules.md)、[「lint」の節](specifications.md#lint)）。
- **生の CSS**：媒体契約の外で見た目を変える抜け道になるので設けない（[golem-html ADR 0001](golem-html/adr/0001-xhtml-serializer.md)、[「style.toml」の節](specifications.md#styletoml)）。
- **fmt の表の列揃え、本文の折り返し、整形の規則の設定**：整形の結果が環境によって揺れず、書き手の改行を変えないことを優先したので作らない（[golem-fmt ADR 0001](golem-fmt/adr/0001-formatter.md)）。
- **式の拡張**：条件式、繰り返し、文字列の演算子は、書籍の原稿の計算で要る場面が少ないので、必要が明らかになるまで加えない（[golem-eval ADR 0001](golem-eval/adr/0001-expression-language-and-numerics.md)、[golem-parser ADR 0004](golem-parser/adr/0004-inline-grammar.md)）。
- **フォントの難読化と Type 3 による埋め込み**：v1 の出力に要らないので、ADR が扱わないと決めた（[golem-font ADR 0002](golem-font/adr/0002-subsetting-and-embedding.md)、[golem-html ADR 0001](golem-html/adr/0001-xhtml-serializer.md)、[golem-epub ADR 0001](golem-epub/adr/0001-epub-packaging.md)）。
- **複雑な文字体系の検証**：Golem の対象を和文と欧文に限るので、アラビア文字やインド系の文字は確かめない（[golem-font ADR 0001](golem-font/adr/0001-shaping-and-metrics.md)）。
- **固定レイアウトの EPUB**：EPUB は幾何を持たないリフローの媒体として扱うので作らない（[golem-epub ADR 0001](golem-epub/adr/0001-epub-packaging.md)、[「設計原則」の節](specifications.md#設計原則)）。
- **ICC プロファイルによる Web の色変換**：画面の色は印刷の色の近似でよいと決めたので、差が問題になるまで扱わない（[golem-html ADR 0001](golem-html/adr/0001-xhtml-serializer.md)）。
- **musl の malloc の速度**：GHC のヒープは RTS が自前で管理して影響が限られるので、問題になるまで扱わない（[docs/adr/0004](adr/0004-binary-distribution-and-release.md)）。
- **utf-32 の交渉と、`lsp` パッケージを使わない LSP の実装**：UTF-16 で常に応えられ、`lsp` への細工は一か所に閉じ込められるので採らない（[golem-lsp ADR 0002](golem-lsp/adr/0002-utf8-position-encoding.md)）。
- **PDF のリンクのほかの注釈**：テキストの注釈（付箋）、ハイライト、フォームのフィールド、添付ファイルの注釈は作らない。v1.0.0 の「PDF のしおりとリンク」の「リンクのほかの注釈も扱う」は、元の v2 の項目の「注釈」を合わせたときに残った語で、使う場面が書かれておらず、LaTeX との差の調査にも InDesign の調べにも不足が挙がっていない。PDF/X-4 と PDF/A-2 の注釈の制約を照合する手間も増える（[docs/adr/0267](adr/0267-pdf-bookmarks-and-links-inside-the-document.md)）。
- **diagnostics と CLI の文言の多言語化**：v1 の diagnostics と使い方の文言は日本語だけと決めたので扱わない（[golem-syntax ADR 0001](golem-syntax/adr/0001-source-spans-and-diagnostics.md)、[golem-cli ADR 0004](golem-cli/adr/0004-usage-error-exit-code.md)）。
- **Markdown の書き出しと取り込みの往復**：[root ADR 0606](adr/0606-markdown-output-target.md) で書き出した Markdown を [root ADR 0607](adr/0607-import-markdown-as-golem-source.md) で取り込み直すと元の原稿に戻ることは、約束しない。取り込みはほかのツールで書いた原稿を Golem に移すため、書き出しは本を Web で公開するためにあり、書き出した Markdown を取り込み直す使い方はどちらの用途にも無い。見出しの番号、ほかのファイルへのリンク、画像のパスは、取り込み直すと元に戻らない（[root ADR 0619](adr/0619-drop-the-markdown-round-trip-of-adr-0607.md)）。
