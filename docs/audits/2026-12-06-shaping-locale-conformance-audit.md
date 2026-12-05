# シェイピングのロケール差分の監査

- 日付 2026-12-06
- 監査対象 dca926e0c2f3c35f9074210d0311829aea4964cd
- 試験のコード 6a5d9347f1d2f0bd155b827ab4e7605d0e16e13b
- 範囲 root [ADR 0002](../adr/0002-determinism.md)、[0029](../adr/0029-environment-variation-determinism-test.md)、[0038](../adr/0038-env-determinism-quick-on-pull-requests.md)、[0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) と [golem-pdf ADR 0016](../golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md) に関係する PDF の出力差分
- モデル gpt-6-astra（auditor）。推論強度の指定なし。auditor の設定は medium
- 監査前後の作業ツリーに差分なし

## 1. main と導入前の CI の比較

対象: `dca926e0`（`ff6ddf040` と同一ツリー）。Astra、読み取り専用監査。新しいビルド実行は未確認。

1. **高・確定**: PDF の環境差分が残る。`rg -n 'FAIL combined' /tmp/golem-0016-{main-env-retry,base-env-145667491367,base-env-145701118340}.log` は各ログで同じ2入力、計6失敗を返す。根拠は順に `:948,952`、`:1358,1362`、`:969,973`。root [ADR 0029](../adr/0029-environment-variation-determinism-test.md) `docs/adr/0029-environment-variation-determinism-test.md:54–64` のバイト比較を `scripts/env-determinism/check.sh:274–282` が実行して検出している。導入前からの失敗は確認できるが、同じ原因・同じ差分とは断定できない。
2. **中・確定**: 現ログだけでは原因を特定できない。`check.sh:231` は出力を削除し、`:282` は表示からハッシュを除く。最新ログ `:949–954` に残るのは PDF の相対パスだけ。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `docs/adr/0581-use-sofel-for-shaping-and-font-processing.md:32,73` が求める出力差・構造・テキスト抽出の照合は未確認。次の再現では基準と変更後の PDF を保存し、ハッシュ、オブジェクト、埋め込みフォント、抽出テキストを比較する必要がある。
3. **中・推奨、原因は未確認**: 最小再現はまず各入力の基準環境を2回、次に `--only combined --input haru-to-shura`。再現後は同じ入力に `--only caps-one`、`--only caps-two` を単独適用する。`check.sh:205–209` では combined が複数条件と `-N2` を同時変更するため、現在の証拠は並行処理への帰属を支えない。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `:55,74` に対応する並行比較テストは `modules/golem-font/test/ConcurrencySpec.hs:35–54` に存在するが、この2冊の出力一致を保証する試験ではない。上記再現コマンドは未実行。
4. **問題なし・確認範囲限定**: PR の quick 検査がこの2冊を省く動作は root [ADR 0038](../adr/0038-env-determinism-quick-on-pull-requests.md) `docs/adr/0038-env-determinism-quick-on-pull-requests.md:48–49` と一致する。実装は `.github/workflows/ci.yml:745–749` と `check.sh:237–242`。PR 成功から大規模入力の一致を結論してはいけない。また [golem-pdf ADR 0016](../golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md) `docs/golem-pdf/adr/0016-check-generated-pdf-x-4-against-iso-15930-7.md:69–72` は検査器の範囲を定め、生成処理の修正を別 ADR としている。今回の失敗だけでは PDF/X-4 規格違反や検査器の誤動作は立証されない。
5. **変更なし・確定**: `git diff --stat HEAD dca926e0c2f3c35f9074210d0311829aea4964cd`、`git status --porcelain`、`git stash list`、`git ls-files --others --exclude-standard` は空。`git diff HEAD --binary | shasum` は空入力の `da39a3ee5e6b4b0d3255bfef95601890afd80709`。監査対象のファイル変更はない。

## 2. Colima の x86-64 エミュレーション

1. **確認済み**: `file …/bin/golem` は x86-64 ELF、動的リンカー `/lib64/ld-linux-x86-64.so.2`。`shasum -a 256 …/bin/golem` は提示値 `e74dfb61…80cf0f` と一致。取得後の対象バイナリは識別できるが、配布側チェックサムとの一致は未確認。
2. **中・推論**: 報告された `ld-linux --list` の exit 139 は、PDF 生成に入る前の障害を示す。エミュレーション、ローダー、ELF の組合せを疑う根拠になるが、原因の確定や Golem のコードへの帰属はできない。`docker ps -a` はソケットへの `permission denied` で、監査側では再現未確認。
3. **高・試験条件の不足**: シェルの `nproc=2` は GHC の capability 数を証明しない。`scripts/env-determinism/check.sh:189,205–209` は基準の GHCRTS 未指定と変更後の `-N2` を比較する。2 CPU の環境では CI と同じ並行度差が生じない可能性があり、再現成功・不成功の解釈には実際の RTS 設定が必要。
4. **次の試験・未実行**: 最も交絡が少ない経路は実 Linux x86-64 runner で同じ成果物を使い、`sha256sum`、ローダーの `--list`、`golem --version` を順に確認後、基準2回と combined を比較すること。明示 QEMU は同じ ELF・rootfs のまま実行系だけを替える対照試験になる。`git status --porcelain` は空、監査対象 HEAD は `ff6ddf040` のまま。

## 3. Linux x86-64 での単独条件の比較

1. **高・確認済み**: `rg -n 'exit=|FAIL|ok   ' /tmp/golem-env-job-{145804170936,145804171166,145804171200}.log` で21比較中6差分・15一致。春と修羅と牛山ホテルは combined 各2回・locale-eucjp 各1回で差分（前2ログ `:232–251`）、平将門は7比較一致（末尾ログ `:232–245`）。root [ADR 0029](../adr/0029-environment-variation-determinism-test.md) `docs/adr/0029-environment-variation-determinism-test.md:54–64` が検査対象とする PDF バイトの差分が残る。
2. **確認済み**: ジョブ success は比較成功を意味しない。`.github/workflows/pdf-env-byte-repro.yml:53–58` は比較の終了コードを回収し、`rc=1` を許容して成果物の存在を確認する。今回の6件はログに `exit=1` と `FAIL` があり、調査ジョブが成功したという解釈だけが正しい。
3. **強い証拠・限定あり**: `check.sh:195,215,221` の locale-eucjp は LC_ALL だけを変えて起動するため、対象2冊ではロケール変更だけで差分を誘発できる。caps-one/two、sde-zero、root-path の単独変更は今回一致した。ただし combined と同一のバイト差か、LC_ALL のどのカテゴリが原因か、他条件との相互作用がないかは未確認。
4. **有力な静的候補・原因未確定**: `rg -n 'setlocale|srLanguage|shapeRequest' …` で、`modules/golem-font/src/Golem/Font.hs:277` の既定言語は空、`modules/golem-font/cbits/golem/golem_font.c:373,406–417` は空言語をプロセスの LC_CTYPE で補い、sofel の言語・シェイピング計画へ渡す。環境が描画へ入る経路は存在する。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `docs/adr/0581-use-sofel-for-shaping-and-font-processing.md:28,55` に照らし、明示言語を固定した場合との比較が必要。該当2ファイルの `git diff dca926e0 -- …` は空。
5. **最短の追試・未実行**: 春と修羅1冊に絞り、LC_ALL を外した `LANG=C.UTF-8; LC_CTYPE=ja_JP.eucJP` と基準を比較し、次に `LC_ALL=ja_JP.UTF-8` と比較する。前者でカテゴリ、後者で日本語ロケールと文字コードを切り分けられる。さらに同じ文字列・フォントのシェイピングを空言語と明示 `ja` で比較すれば、上記補完経路への帰属を確かめられる。`git status --porcelain` は空、HEAD は `6a5d9347f`、編集なし。

## 4. 保存した PDF のオブジェクト比較

1. **高・確認済み**: `python3` の `hashlib.sha256` で成果物6 PDF を再計算し、`/tmp/golem-env-object-comparison.txt:1,10–11` の値と一致。対象2冊は差分、平将門は一致。root [ADR 0002](../adr/0002-determinism.md) `docs/adr/0002-determinism.md:31` の「ロケールを出力に影響させない」に違反する。root [ADR 0029](../adr/0029-environment-variation-determinism-test.md) `docs/adr/0029-environment-variation-determinism-test.md:54–64` の検出は正当。
2. **強い証拠・再解析は未確認**: 比較記録 `:2–9,12–19` は各8項目（7オブジェクト＋トレーラー）の差を示す。`/tmp/golem-env-stream-diff.txt:34–37,59–63,121–124` は U+0027 の CID 変更と描画座標差を示し、ID だけの揺れではない。牛山ホテルの抽出差は同記録 `:129–132` の空白1個。ただし qpdf/pdftotext はこの監査環境の PATH に無く、構造・抽出の独立再実行と見た目の照合は未確認。
3. **有力候補・因果確定前**: `modules/golem-font/cbits/golem/golem_font.c:373,406–417` の LC_CTYPE→暗黙言語→計画生成が差分の説明になる。`rg -n 'shapeRequest|srLanguage' modules --glob '*.hs'` では組版側 `modules/golem-typeset/src/Golem/Typeset/FontProvider.hs:264,337` の両経路が空言語を渡す。U+0027 単体または短い実文で、空言語／明示言語、C／日本語ロケールのグリフと配置を比較する追試が必要。
4. **最小案・設計判断**: Golem.Font の空言語だけを環境非依存にする方が、上記2経路と今後の呼び出しを同時に覆う。PDF 組版側だけへの固定は局所的だが、純粋な `shapeUnits`（`Golem/Font.hs:285–286`）に環境依存を残す。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `:24,28` の既存規則維持との関係を新 ADR に明記し、明示 `srLanguage` はそのまま尊重する必要がある。
5. **重要な未確定事項**: 空文字を渡すことと「従来の C ロケール相当」は同義と未確認。現在の C 側は空言語を補完してから `sofel_language_create` に渡すため、補完削除・固定 `"C"`・固定 `"und"` の同値性を仮定してはいけない。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `:32,73` に従い、既存基準のグリフ・配置・PDF と比較して固定値を選ぶ。`git status --porcelain` は空、HEAD `6a5d9347f`、編集なし。

## 5. Native C ラッパーの比較

1. **強い証拠・比較を再確認**: `python3` で3つの `.txt` を全行比較し、各30ケース、original の暗黙言語は基準に対し4/6差、no-tag/fixed-c は0/6差、明示言語は各0/24差を確認した。`/tmp/golem-font-locale-probe.imMk44/probe.c:9,20–32` は LC_CTYPE、5言語指定、2方向を制御し、全グリフと4配置値を出力する。クラスタ値は出力しておらず未確認。
2. **強い因果証拠・適用範囲限定**: `diff -u modules/golem-font/cbits/golem/golem_font.c …/no-tag.c` は環境由来の補完除去を確認できる。元実装 `:373,406–410` の補完を外すと差が消えるため、この短文・フォント・native ライブラリでは暗黙言語補完が差を生む証拠が強い。ただし保存ログの再集計であり、実行ファイルの再リンク・再実行と Linux PDF 全体への因果帰属は未確認。
3. **本番候補として妥当**: no-tag の `:387,392–399` は無指定なら言語を NULL のまま sofel に渡し、非空の明示言語は従来どおり渡す。環境を参照せず、架空の言語 `"c"` を指定しない最小案になる。ただし「sofel の既定」と「従来の C ロケール相当」の一般的同値性は立証されていない。今回の1短文で一致したという記録に限定する。
4. **新 ADR に必要な決定**: Golem.Font 全体で空言語を環境非依存の無指定として扱い、明示言語を維持すること、root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `docs/adr/0581-use-sofel-for-shaping-and-font-processing.md:24,28` の規則維持を変更する範囲を明記する。root [ADR 0002](../adr/0002-determinism.md) `:31` と整合する。テストにはプロセスを分けたロケール比較、明示言語のグリフ・配置・クラスタ維持、失敗時の扱いを含める。
5. **残る実機試験**: Linux x86-64 で修正前後を同じフォント・固定 sofel revision でビルドし、対象2冊＋対照について基準、locale-eucjp、locale-ja、combined を比較する必要がある。root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `:32,73` に従い基準 PDF からの変更も構造・抽出で照合し、root [ADR 0029](../adr/0029-environment-variation-determinism-test.md) の全検査を通す。`cat …/VERSION` は `e07b6b990672… aarch64-apple-darwin`、`git status --porcelain` は空、HEAD `6a5d9347f`。

## 6. クラスタを含む比較と root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) の精読

1. **確認済み**: `python3` で3つの `*-clusters.txt` を再集計し、各30件、暗黙言語の差は original 4/6、no-tag 0/6、fixed-c 0/6、明示言語は各0/24だった。`/tmp/golem-font-locale-probe.imMk44/probe-clusters.c:30–33` は負の戻り値を拒否し、各グリフのクラスタと4配置値を出力する。前回のクラスタ未確認は保存結果の比較について解消した。独立した再リンク・再実行は未確認。
2. **中・不変条件の固定対象が不足**: root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) `docs/adr/0585-keep-shaping-language-independent-of-process-locale.md:32` の「同じフォント、文字列、方向、機能」にはスクリプトと可変フォントの位置がない。`Golem/Font.hs:268` と root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) `:28` はこれらもシェイピング入力として扱う。I1 はロケール以外の全入力を固定すると明記した方が、異なるスクリプトにも一致を要求する読み方を防げる。
3. **中・調査条件の記録不足**: root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) `:17` の「固定済みの sofel」は試験の OS、アーキテクチャ、revision を特定できない。今回の C probe は macOS arm64、前段 `:15` は Linux x86-64 なので、同じ実機での因果試験と読ませない記録が必要。`probe-clusters.c:20–28` の明示4言語、2方向、短文1種類という範囲も記すと24件の意味を再現できる。
4. **問題なし・文書の規則として確認**: `nl -ba` で root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) 全63行を精読した。`:21–23` は空言語だけを変更して root [ADR 0581](../adr/0581-use-sofel-for-shaping-and-font-processing.md) の変更範囲を限定し、`:33,38,47` は明示言語のクラスタを含む維持を要求している。`:42–50` は全環境検査と修正前後の基準 PDF 一致を別条件にしており、短文 probe の成功を PDF 全体の成功と混同していない。
5. **未確認範囲**: root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) の A1/A2 は未達成として扱う。動作中の run `47562540474` は今回の結果に含めていない。`git rev-parse HEAD` で提案 checkout は `dca926e0`、`git status --porcelain` は未追跡の ADR と監査記録の2件。監査による編集なし。

監査後に、I1 の固定条件と試験の OS、アーキテクチャ、revision、明示言語を ADR 案に追記した。

## 7. Linux での修正候補と基準 PDF の比較

1. **確認済み**: `rg -n 'All 99|FAIL|SKIP|cmp ' /tmp/golem-env-candidate-job-145806894309.log` と Python の行集計で、golem-font 99件成功（`:699`）、対象比較9件成功（`:765–800`）、完全環境検査140件成功（`:811–950`）、検査の FAIL・SKIP は0件を確認した。
2. **確認済み**: `cmp` は実際のファイル比較である。`.github/workflows/pdf-env-byte-repro.yml:89–97` は3入力×3条件について、旧基準 PDF と候補の基準／変更環境 PDF を各1回、計18回比較する。ログ `:758` の `bash -e` と比較後の次ステップ開始 `:801` により、非ゼロ終了を無視していない。27個の SHA-256 表示も各入力で一致している。
3. **強い因果証拠**: workflow `:58–70` は runner 内で暗黙言語のロケール補完だけを除去し、`:76–77` で候補をビルド・試験する。旧基準は別 run `47561687300` の成果物（`:78–90`）。対象2冊の環境差を解消しつつ従来の基準 PDF を保つ候補として支持される。ただし全入力の修正前後一致は未確認であり、140件は候補内の環境間比較を意味する。
4. **完了範囲を確認**: workflow `:100–104` は `--quick` なし、必須ロケール・フォントを有効にしており、対象2冊と両マニュアルまで成功した（ログ `:946–950`）。root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) の A1/A2 に対応する候補試験の証拠は揃った。ただし候補変更を恒久実装し、その版で回帰テストと通常 CI を通した証拠ではない。
5. **本番反映は未完了**: `git rev-parse HEAD` は診断版 `52a1ff589`、`git status --porcelain` は空。候補修正は workflow 内の一時適用であり、主ブランチの修正完了とは扱えない。root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) の人間レビュー、採択、その後の恒久実装・ロケール別回帰テスト・仕様書と README の更新・通常 CI・マージが残る。監査によるファイル変更なし。

## 8. 全入力の基準出力の比較

1. **確認済み**: `git rev-parse HEAD` は `482c69e8c68ee32799e50cb97cddca4af305aa33`、`git status --porcelain` は空。`git diff dca926e0 --stat` は診断 workflow と検査ハーネスの2ファイルだけで、本体の恒久修正は含まない。
2. **強い再現証拠**: workflow ` .github/workflows/pdf-env-byte-repro.yml:113–122` は旧バイナリの SHA-256、終了値1、SKIPなし、指定2件だけの FAIL を検査する。ログ `/tmp/golem-env-corpus-job-145809891162.log:851,867,871` はハッシュ確認成功と2件の失敗を示す。Python 行集計でも旧版は18一致・2差分・SKIP 0。
3. **上書き問題なし**: `scripts/env-determinism/check.sh:230–231` は基準だけを入力名 `$b_input` で保存し、`:283` は各入力の基準を一度だけ生成する。`:62–64` の入力名は重複のない20件。workflow `:114,129` は旧版と候補を別ディレクトリへ保存するため、条件間や新旧間の上書きで差が消える構造ではない。
4. **比較範囲を確認**: `check.sh:223–229` の一覧は全生成ファイルの相対パスと SHA-256、終了値、stdout/stderr の SHA-256 を含む。workflow `:132–134` は候補一覧20件を要求し、`diff -r` 成功後だけ一致を表示する。ログ `:884` は `bash -e`、`:1032` は一致表示。したがって20入力の基準出力一覧が新旧で一致した証拠になる。
5. **候補試験成功、本実装は別**: Python によるログ `:876–1032` の集計は候補140比較成功、FAIL 0、SKIP 0。採択後の修正方針を支持するが、runner 内だけの補完除去（workflow `:58–70`）の結果である。採択 PR #1516 のマージ状態は今回未確認。恒久実装、回帰テスト、文書更新、そのコミットの通常 CI と主ブランチへの反映は、この試験の完了範囲に含まれない。

## 9. 本実装前の回帰テスト

1. **赤試験成立・確認済み**: `rg -n 'I1|I2|FAIL|expected:|but got:' /tmp/golem-font-0585-red.log` は2件中 I1 だけ失敗、I2 成功（`:53–62`）。先頭グリフ／送りが `8/169` 対 `17407/205` で異なり、浮動小数点誤差ではない。`git diff HEAD -- modules/golem-font/cbits/golem/golem_font.c` は空、HEAD は採択後 `8a23b7d8`。
2. **I1/I2 の対象を確認**: `modules/golem-font/test/Main.hs:64–66,107–116` は実 Noto Serif JP、`'CURTAIN`、横組み・縦組み、空言語／`ja`／`en` のグリフ・クラスタ・4配置値を比較する。採択済み root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) `:33–39,48–49` の具体例に対応する。I1 は最初の不一致で止まるため、この赤ログ単独では日本語 UTF-8 側のアサーション結果までは示さない。
3. **偽の成功なし・確認済み**: `Main.hs:71–78` は同じ実行ファイルを新プロセスで起動し、終了成功と出力3行を要求する。`:94–97` は `GOLEM_REQUIRE_LOCALES=1` のとき3ロケールを必須にする。任意ロケール不足時の SKIP 分岐 `:110` は存在するが、今回の必須設定ではそこへ黙って落ちない。
4. **CI 接続は静的に妥当**: `.github/workflows/ci.yml:729–737` は env レーンで日本語ロケール生成後、必須設定と `TASTY_PATTERN="root ADR 0585"` により2件を選ぶ。`scripts/ci/test.sh:2056–2060` もその接続を検査する。今回のログでパターンによる実選択は確認できるが、変更後 Linux CI 自体は未確認。
5. **版と検証範囲**: `/tmp/golem-font-0585.project` は GHC 9.10.3 とルートの native sofel を指定し、その `VERSION` は `e07b6b990672… aarch64-apple-darwin`。ログ末尾の Cabal ログ書き込み権限エラーはテスト失敗とは別件。作業ツリーにはテストに加えて CI・README・仕様書の変更もあるが、C 本体は未変更。A1/A2 の本実装版検証は残る。監査による編集なし。

## 10. 修正後のロケール回帰テスト

1. **候補との一致を確認**: Python で `git show dca926e0:modules/golem-font/cbits/golem/golem_font.c` に診断 workflow と同じ変換を適用し、現在の C と比較した。追加コメント1行を除き完全一致（`True`）。Linux 試作と本実装の処理差はない。
2. **採択内容と一致**: `golem_font.c:391–393` は空言語を NULL のまま渡し、非空だけを従来の `sofel_language_create` に渡す。固定タグの追加はない。root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) `:21–23` の変更範囲と一致し、`git diff -- README.md docs/specifications.md` の説明も、無指定の環境非依存と明示言語の維持に合致する。
3. **必須設定で緑を確認**: `rg -n 'I1:|I2:|All 2' /tmp/golem-font-0585-focused-green.log` は2件成功（`:3–6`）。赤ログの I1 失敗から解消した。`Main.hs:88–101,138–149` は別プロセスの正常終了と構造化出力を検査し、明示言語を保存済み参照値と比較するため、親子プロセスの失敗を成功扱いしていない。
4. **スキップの扱いを確認**: optional ログ `:6–7` は「2件成功」と「1件スキップ」を併記するため、報告上は I1 未検査・I2 成功と数える必要がある。required ログ `:3,13,24` は2件とも失敗。`Main.hs:117–120` が必須ロケール不足を拒否しており、必須 CI での偽の成功はない。
5. **検証範囲**: 今回は macOS の対象2件と不足ロケール対照を確認した。全 native suite は範囲外。本実装コミットの Linux CI、root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) A1/A2 の最終確認、主ブランチへの反映は完了と扱わない。監査による編集なし。

## 11. macOS のフォントテスト全件

1. **確認済み**: `rg -n '0585|All 101|Test suite|permission' /tmp/golem-font-0585-green{,-direct}.log` で、直接実行101件成功（direct `:121`）、Cabal 経由101件成功・suite PASS（green `:138–139`）を確認した。直接実行の終了値0は親の実行報告によるもので、ログ自体には終了値の記録がない。
2. **環境試験の実施を確認**: I1/I2 は direct `:118–119`、green `:135–136` で両方成功。両ログに `SKIP`・`skipped` はない。既確認の `Main.hs:117–120` は必須ロケール不足を失敗させるため、提示された必須設定下でロケール検査を省いた成功ではない。
3. **テスト失敗と区別**: green `:143` の `/Users/tett23/.cabal/logs/build.log` 書き込み拒否は suite PASS の後に発生している。テスト101件の成功は確認できるが、Cabal コマンド全体の正常終了とは記録しない。直接実行はこの追記処理を経由しない。
4. **残項目**: macOS native の全フォント試験は確認済み。本実装コミットの Linux CI、必須ロケールでの I1/I2、完全環境検査、root [ADR 0585](../adr/0585-keep-shaping-language-independent-of-process-locale.md) A2 の旧基準 PDF 一致と主ブランチへの反映は別途確認が必要。監査による編集なし。
