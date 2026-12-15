# 同梱 8 種の分綴を個別に評価する

現行の Golem が同梱する 8 種を対象とし、誤分綴と分綴漏れを言語別に数える。
スペイン語には前回の再学習版を使い、ほかは追加語彙で試した。
米国英語と英国英語は、比較する hyph-utf8 のパターンと例外を別々に指定する。
[調査記録](../../../2026-12-05-hyphenation-dependencies.md#同梱言語ごとの追加語彙での評価)

結果は、現行と同じ単一表、4 表の組み合わせ、組み合わせから再学習した単一表の三つに分かれる。
[単一表の比較](results/single/) ／ [4 表の比較とパターン](results/combination/) ／ [再学習した単一表の比較](results/distilled/) ／ [出典ごとの追加確認](results/audit/)

## 英国英語の組版例

リポジトリのルートで次を実行すると、現在の Golem の照合器で 2 表の計 28 語分の予測を確認できる。
`en-gb` は現行の同梱パターンと例外、`en` は UTFPatgen による米国英語の初回学習の表である。
`∅` は分綴位置がないことを示す。

```sh
study=docs/research/hyphenation-fixtures/pattern-study
awk -F '\t' 'NR > 1 {
  if ($5 == "∅") $5 = ""
  if ($6 == "∅") $6 = ""
  OFS = "\t"
  print "en-gb", "upstream", 2, 3, $2, $5
  print "en", "generated", 2, 3, $2, $6
}' "$study/bundled/british-typography.tsv" |
  runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
    "$study/CheckPatterns.hs" "$study/utfpatgen/generated/patterns" \
    modules/golem-layout/data/hyphenation
```

英国の発音から綴りの境界を推定する試験では、データセットの `dataset.jsonl` を指定する。
組版例 14 語は表の学習と検証から外し、別に採点する。
結果の `results.json` には、推定した位置との比較と、組版例での誤分綴と分綴漏れを記録する。

```sh
node "$study/bundled/british-ipa.mjs" "$PWD" "$ipa_dataset" "$trainer" "$work/uk-ipa"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/uk-ipa/generated" modules/golem-layout/data/hyphenation \
  < "$work/uk-ipa/checks.tsv"
```

### 英国刊行本に印刷された位置

[ダーウィン初版のスキャン](https://darwin-online.org.uk/converted/pdf/1859_Origin_F373.pdf) の PDF ページ 18～21、40、110、190 を使う。
取得した PDF の SHA-256 は `59304e30bb9fa8f8d1e54e2160e7c7b82482fc80d45b691c63138c719449166f` である。
[転記した行末位置](darwin-observed-breaks.tsv) には、PDF 上のページと本文のページ番号が両方入っている。
英国の IPA の選定表と、米国英語の Moby、GCIDE、CELEX 由来の語彙で学習した単一表を先に生成する。
下の `$us_native` に後者の出力ディレクトリを指定する。

```sh
study="$PWD/docs/research/hyphenation-fixtures/pattern-study"
upstream=modules/golem-layout/data/hyphenation
out="$work/uk-darwin"
mkdir -p "$out/generated"
uk_ipa="$work/uk-ipa"
selected=$(node -p 'require(process.argv[1]).selected' "$uk_ipa/results.json")
cp "$uk_ipa/generated/$selected.pat.txt" "$out/generated/uk-ipa.pat.txt"
cp "$us_native/en-us.pat.txt" "$out/generated/us-native.pat.txt"
cp "$study/utfpatgen/generated/patterns/en.pat.txt" "$out/generated/"
node "$study/bundled/british-printed-breaks.mjs" \
  "$study" "$upstream" "$study/bundled/darwin-observed-breaks.tsv" "$out" \
  "$out/generated/uk-ipa.pat.txt" "$uk_ipa/$selected/words" \
  "$out/generated/us-native.pat.txt" "$us_native/words"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$out/generated" "$upstream" < "$out/checks.tsv"
```

## 追加語彙の出典

| 言語 | 入力と抽出方法 |
| --- | --- |
| 米国英語 | GCIDE 0.54 の Webster 系の見出し語。`ent` の綴りと `hw` の文字を照合し、綴り内の音節記号とアクセント記号を区切りに読み替えた。史料の時代差があり、現在の組版規範の完全な正解集合ではない。 [GCIDE の配布元](https://gcide.gnu.org.ua/download) |
| 英国英語 | 英語版 Wiktionary の注記のうち、個別の分綴に `UK` のタグがある語。19 世紀の Savage の印刷辞典と CELEX 由来の著者公開データも点検した。 [Wiktextract の配布元](https://kaikki.org/dictionary/rawdata.html) ／ [Savage](https://www.gutenberg.org/files/77410/77410-h/77410-h.htm) ／ [CELEX 由来データの論文](https://aclanthology.org/P10-1038/) |
| ドイツ語 | ドイツ語版 Wiktionary の 2026 年 11 月 1 日版のうち、ドイツ語の `hyphenations.parts` が見出し語に戻る例。 [Wiktextract の配布元](https://kaikki.org/dewiktionary/rawdata.html) |
| フランス語 | LeXiK の `orthocode` から、固有名詞を除き、発音の信頼度が A、B、R の語を採った。区切りは発音から綴りに写した位置である。Lexique を含む複数の情報源が使われている。 [LeXiK の区切りと来歴](https://lexique.lectura.world/documentation) ／ [配布データ](https://huggingface.co/datasets/lecturaworld/lexik) |
| イタリア語 | イタリア語版 Wiktionary の 2026 年 11 月 1 日版のうち、旧ベンチマークにない見出し語。発音用に付いた母音のアクセントは、境界を保ったまま見出し語の綴りに戻した。 [Wiktextract の配布元](https://kaikki.org/itwiktionary/rawdata.html) |
| オランダ語 | オランダ語版 Wiktionary の 2026 年 12 月 1 日版の `Woordafbreking` のうち、分割片を連結すると見出し語に戻る例。 [ダンプ](https://dumps.wikimedia.org/nlwiktionary/20261201/) ／ [注記の方針](https://nl.wiktionary.org/wiki/WikiWoordenboek:Woordafbreking_in_het_Nederlands) |
| ポルトガル語 | ポルトガル語版 Wiktionary の 2026 年 12 月 1 日版のうち、旧ベンチマークにない見出し語。明示的な音節引数があり、見出し語に戻る行を採った。 [ダンプ](https://dumps.wikimedia.org/ptwiktionary/20261201/) |

取得した辞書の原文と GCIDE で学習したパターンはこのディレクトリに同梱しない。
公開語彙を使う言語の生成物を製品で配るときは、各出典の帰属と配布条件を確かめる。
初回の追加語彙試験では、CELEX 由来のデータを照合に限って使った。
後述の米国英語の試験では CELEX 由来の語彙も学習に使い、生成した重みと表は調査の作業先に置いた。
このディレクトリに置いたイタリア語とオランダ語のパターンは CC BY-SA 4.0 とする。
[ライセンス](https://creativecommons.org/licenses/by-sa/4.0/)

## 米国英語の文字文脈モデル

Moby Hyphenator II の `mhyph.txt`、GCIDE 0.54 から取り出した `gcide.wlh`、Trogkanis と Elkan が公開した CELEX 由来の `Englishdataset` を使う。
入力ファイルと Golem の比較用パターンと例外の SHA-256 は集計に記録する。
CELEX 由来のデータは試験だけに使う。
[Moby の配布元](https://github.com/Hyneman/moby-project/blob/672f6bdca054c42d375f065ffee87e8ceba0c242/moby/mhyph/mhyph.txt) ／ [GCIDE の配布元](https://ftp.gnu.org/gnu/gcide/gcide-0.54.tar.gz) ／ [CELEX 由来の評価データ](https://cseweb.ucsd.edu/~elkan/hyphenation/Englishdataset)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
upstream=modules/golem-layout/data/hyphenation
mkdir -p "$work/en-us"
curl -fLsS -o "$work/en-us/mhyph.txt" \
  https://raw.githubusercontent.com/Hyneman/moby-project/672f6bdca054c42d375f065ffee87e8ceba0c242/moby/mhyph/mhyph.txt
curl -fLsS -o "$work/en-us/gcide.tar.gz" https://ftp.gnu.org/gnu/gcide/gcide-0.54.tar.gz
tar -xzf "$work/en-us/gcide.tar.gz" -C "$work/en-us"
node "$study/bundled/extract.mjs" gcide "$work/en-us/gcide-0.54" > "$work/en-us/gcide.wlh"
curl -fLsS -o "$work/en-us/Englishdataset" https://cseweb.ucsd.edu/~elkan/hyphenation/Englishdataset
node --max-old-space-size=6000 "$study/bundled/american-transfer.mjs" \
  "$upstream" "$work/en-us" "$work/en-us-context"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/en-us-context" "$upstream" < "$work/en-us-context/checks.tsv"
```

ASCII の英字だけからなる 5 字以上の語について、候補位置は前 2 字、後ろ 3 字を確保できる範囲に絞る。
Moby と GCIDE の綴りはハッシュで同じ側へ分け、学習または検証に使った綴りを CELEX 由来の試験からも除く。
同じ語幹を持つ別の語形が集合をまたぐ場合がある。
文脈モデルの重みには Moby と GCIDE の分割位置だけを使い、モデル間の重みと採点の閾値を検証語で選ぶ。
両指標のうち基準に対する比が一番大きいものを最小化し、同点なら比の平均が小さい方を採る。
既存表を併用する設定は、既存表が位置を選んだ場合と選ばなかった場合に異なる閾値を使う。
閾値を決めた後に試験語を採点する。
`CheckPatterns.hs` で照合するのは hyph-utf8 の予測である。

### CELEX 由来の語彙を学習に加える

前節と同じ入力を使い、CELEX 由来の綴りも学習、検証、試験に分ける。
綴りの分割は 3 出典で共通にし、出典ごとにモデルを学習する。
3 出典の検証用の語について両指標の基準に対する比を取り、その最大値を最小にする設定を選ぶ。
閾値を固定して評価した後、前節の試験にも検証にも出なかった綴りの結果を別に集計する。
同じ設定で USGS に明示された位置を確認し、語彙試験とは別に記録する。
学習した重みの配布条件は確認していない。

```sh
node --max-old-space-size=6000 "$study/bundled/american-celex-transfer.mjs" \
  "$upstream" "$work/en-us" "$work/en-us-celex"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/en-us-celex" "$upstream" < "$work/en-us-celex/checks.tsv"
```

### Golem の照合器が読める米国英語の単一表

前節と同じ分割を使い、USGS の fixture の綴りと構成語を学習区分から除く。
学習区分の位置について、過半数が示す分綴位置を正解にして UTFPatgen の 4 段階で学習する。
学習後に各語を照合し、位置ごとに最高値を出したパターンの奇数ウェイトがラベルと一致する頻度を求める。
ラベルの重みは Moby、GCIDE、CELEX 由来の順に 1、1、4 とする。
正解と誤りのカウントに各 1 を加えて算出した正答率が 0.90 未満の奇数ウェイトを取り除く。
このコマンドは検証で固定した方式を再現する。
検証した候補の集計は `results/transfer/en-us-native-validation.json` に置く。
生成した表は作業先に置く。

```sh
node --max-old-space-size=4096 "$study/bundled/american-native-table.mjs" \
  "$upstream" "$work/en-us" "$work/en-us-native" "$trainer"
shasum -a 256 "$work/en-us-native/en-us.pat.txt"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/en-us-native" "$upstream" < "$work/en-us-native/checks.tsv"
```

生成表の SHA-256 は `90bef2ef5353f25ad5e74085c05cd2741ac50fe44e2ea1ba36f875c36f30fd21` である。
`GOLEM_US_NATIVE_REUSE=1` を付ける場合は、学習済みの `compact.pat.txt` を作業先に配置する。
`GOLEM_US_NATIVE_MOBY_ONLY=1` は、学習に Moby だけを使い、正答率が 0.90 未満の奇数ウェイトを次の偶数に上げる対照を再現する。
この対照には別の出力先を使う。
対照の表の SHA-256 は `d09820d53fb0429f7a1e0ed0cff6fb1489445b06d95fb25704c934aa929902c0` である。
`GOLEM_US_NATIVE_MOBY_GCIDE=1` は、Moby と GCIDE で学習し、検証で選んだ 0.85 未満の奇数ウェイトを次の偶数に上げる対照を再現する。
この設定では CELEX 由来の綴りと位置を検証と試験に使う。
学習語と信頼度の計算は Moby と GCIDE から取得する。
この対照には別の出力先を使い、生成表の SHA-256 は `aabb60eb2bc689eb5b3ca0597742605722759ecac38076a68b7211436b2f03d1` となる。

### American Heritage Dictionary の追加照合

学習済みの Moby、Moby と GCIDE、3 出典の各表と、それぞれに対応する学習語のファイルを `american-heritage-check.mjs` に渡す。
全 24 語、候補の学習に使わなかった 10 語、正規化後の全出典にない 5 語の採点を `results.json` に保存する。
[見出し語と辞書の表記](american-heritage-headwords.tsv) ／ [保存した結果](results/transfer/en-us-american-heritage.json)

## オランダ語の単一表と別出典の語彙

pat-gen-opt の Wiktionary 語彙から抽出した綴りを使う。
評価用の `dictionarywords.txt` と `loanwords.txt` は、syllabify-torch のコミット `0fcc12ba9a05958d21aa830af41f9ce6667bce96` の `datasets` から取得する。
借用語の綴りは学習と検証から除く。
Wiktionary と CELEX 由来の共通語は、一つの試験集合を両方のラベルで採点する。
旧 2 系列の分割でも試験区分に入る語に絞るには `GOLEM_NL_LEGACY_SUBSET=1` を付ける。

```sh
study=docs/research/hyphenation-fixtures/pattern-study
upstream=modules/golem-layout/data/hyphenation
mkdir -p "$work/nl-native" "$work/nl-check-build"
git -C "$benchmark" show \
  0188cb167374ce3d990e7a91c5e64cdfb2c59aca:data/nl/wiktionary/nl_wiktionary.wlh_dis.wlh \
  > "$work/nl-native/wiki.wlh"
GOLEM_NL_PROFILE=compact GOLEM_NL_TRAIN_CAP=70000 node "$study/bundled/dutch-native-table.mjs" \
  "$PWD" "$work/nl-native/wiki.wlh" "$evaluation/datasets" "$trainer" "$work/nl-native"
ghc -O2 -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
  -outputdir "$work/nl-check-build" -o "$work/nl-check-patterns" "$study/CheckPatterns.hs"
"$work/nl-check-patterns" "$work/nl-native/generated" "$upstream" < "$work/nl-native/checks.tsv"
mkdir -p "$work/nl-native-legacy/compact"
cp "$work/nl-native/compact/native.pat.txt" "$work/nl-native-legacy/compact/native.pat.txt"
GOLEM_NL_REUSE=1 GOLEM_NL_LEGACY_SUBSET=1 GOLEM_NL_PROFILE=compact GOLEM_NL_TRAIN_CAP=70000 \
  node "$study/bundled/dutch-native-table.mjs" \
  "$PWD" "$work/nl-native/wiki.wlh" "$evaluation/datasets" "$trainer" "$work/nl-native-legacy"
"$work/nl-check-patterns" "$work/nl-native-legacy/generated" "$upstream" < "$work/nl-native-legacy/checks.tsv"
```

各出典での採点は `results.json` に書く。
Golem の照合では、現行表、4 表それぞれ、選択の前後の単一表を使う。
15 万語と 40 万語の試験では `GOLEM_NL_TRAIN_CAP` をそれぞれ `150000` と `400000` に変え、別の出力先で学習する。
CELEX 由来の語彙を加える試験では、Wiktionary の上限を 70,000 語に戻し、
`GOLEM_NL_CELEX_UNION=1` を付けて別の出力先を使う。
この設定は CELEX 由来の綴りからさらに 40,000 語を抽出し、共通する綴りは両方の資料の分綴位置で学習する。
約 48 万語の試験は `GOLEM_NL_TRAIN_CAP=400000 GOLEM_NL_CELEX_CAP=250000` を合わせて指定する。
この条件では CELEX 由来の学習区画から 234,329 語が得られ、共通語のラベル同士の差は `shared-labels.json` に出る。
生成した CELEX 由来のラベルを含む表は作業先に置く。
[学習語彙](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/nl/wiktionary) ／ [試験語彙](https://github.com/guslatho/syllabify-torch/tree/0fcc12ba9a05958d21aa830af41f9ce6667bce96/datasets)

オランダ語の正書法の試験には、各実行で生成した `nl.pat.txt` と `compact/words` を使う。
`nl-orthography.tsv` は採点する具体的な位置と、文字の差し替えを伴う行分割の期待値を記録している。
集計では元の綴りとの対応が取れる位置を採点する。

```sh
node "$study/bundled/dutch-orthography.mjs" "$upstream" "$work/nl-orthography" \
  "nl-70k:$work/nl-native/nl.pat.txt:$work/nl-native/compact/words" \
  "nl-150k:$work/nl-150k/nl.pat.txt:$work/nl-150k/compact/words" \
  "nl-400k:$work/nl-400k/nl.pat.txt:$work/nl-400k/compact/words" \
  "nl-celex:$work/nl-celex/nl.pat.txt:$work/nl-celex/compact/words" \
  "nl-celex-large:$work/nl-400k-celex/nl.pat.txt:$work/nl-400k-celex/compact/words" \
  "nl-extended:$work/nl-extended/nl.pat.txt:$work/nl-400k-celex/compact/words"
"$work/nl-check-patterns" "$work/nl-orthography/generated" "$upstream" \
  < "$work/nl-orthography/checks.tsv"
```

### UTFPatgen の学習を途中から続ける

UTFPatgen のコミット `ba4e98d759992cc6a6191fa8679bf088ee057d80` を使い、生成した `utfpatgen.c` と `utfpatgen.h` のあるディレクトリを `trainer_source` に指定する。
以下の例は、約 48 万語で学習した 4 段階の出力から、同じ語で 5 段階目と 6 段階目を学習する。
スクリプトは 0xFF と EOF を区別する一時ビルドで学習済みの表を読み、学習を続ける前に、入力した全パターンが元の形式で出力されることを比較する。
[UTFPatgen](https://github.com/tondach01/utfpatgen/tree/ba4e98d759992cc6a6191fa8679bf088ee057d80)

```sh
sh "$study/bundled/dutch-continue-utfpatgen.sh" "$trainer_source" \
  "$work/nl-400k-celex/compact" "$work/nl-extended"
GOLEM_NL_CELEX_UNION=1 GOLEM_NL_TRAIN_CAP=400000 GOLEM_NL_CELEX_CAP=250000 \
  GOLEM_NL_PROFILE=extended GOLEM_NL_REUSE=1 \
  node "$study/bundled/dutch-native-table.mjs" "$PWD" "$work/nl-native/wiki.wlh" \
  "$evaluation/datasets" "$trainer" "$work/nl-extended"
"$work/nl-check-patterns" "$work/nl-extended/generated" "$upstream" < "$work/nl-extended/checks.tsv"
```

### オランダ語の未使用語を採点する

前の試験区画で 12,000 語より後ろにある語を、選択済みの 3 表と既存の表で採点する。
試験語と各学習辞書、検証区画との重複も確認する。
3 つの保存先を同じ親ディレクトリに置き、`workspace-400k`、`workspace-400k-celex`、`workspace-400k-celex-extended` という名前で指定する。
各保存先には選択した表、`results.json`、`checks.tsv` と学習した綴りのファイルが要る。
6 段階の保存先では学習に使った `words` を `extended/words` に置く。

```sh
node "$study/bundled/dutch-tail-evaluation.mjs" "$PWD" "$work/nl-native/wiki.wlh" \
  "$evaluation/datasets" "$saved_runs" "$work/nl-tail"
"$work/nl-check-patterns" "$work/nl-tail/patterns" "$upstream" < "$work/nl-tail/checks.tsv"
```

## Golem の行分割の比較

ビルド済みの Golem のライブラリで、分綴位置を実際の行分割に渡した場合を調べる。
以下の `en_us_table` に 3 出典から独立生成した米国英語の表のパスを、
`font` に小塚明朝 Pr6N R の OTF ファイルのパスを指定する。

```sh
study=docs/research/hyphenation-fixtures/pattern-study
upstream=modules/golem-layout/data/hyphenation
mkdir -p "$work/line-break-build"
cabal exec -- ghc-9.10.3 \
  -package-id golem-layout-0.1.0-inplace -package-id golem-doc-0.1.0-inplace \
  -package-id golem-font-0.1.0-inplace -package-id golem-syntax-0.1.0-inplace \
  -outputdir "$work/line-break-build" -o "$work/check-line-break" "$study/CheckLineBreak.hs"
"$work/check-line-break" en-US "$upstream/hyph-en-us.pat.txt" "$en_us_table" \
  "$upstream/hyph-en-us.hyp.txt" "$font" > "$work/en-us-line-break.tsv"
"$work/check-line-break" fr "$font" > "$work/fr-line-break-unicode-control.tsv"
"$work/check-line-break" nl "$upstream/hyph-nl.pat.txt" "$work/nl-150k/nl.pat.txt" \
  "$upstream/hyph-nl.hyp.txt" "$font" > "$work/nl-line-break.tsv"
```

各行の `overflows_sp` は 1 pt を 65,536 とした行長超過である。
`lines` は選ばれた改行で区切り、分綴した行の末尾にハイフンを加えて表示する。
この試験では組版後の行を調べ、PDF は出力しない。

## ドイツ語の出典を分けた評価

Wortliste は Hyph-bench のコミット `1afd11e92eac74e6ef59feb891758c5eb6da9270` の `data/de/wortliste/de_wortliste.wlhamb` を使う。
もう一方は 2017 年 5 月 1 日のドイツ語版 Wiktionary から HypheNN-de の作者が抽出した `wordlist.txt` で、SHA-256 は `0aaa5a33f177d7aa69e883a5d7afd0fe7c5993fda5cd67914194a4c8cdf20e5b` である。
両方に出る綴りと、同じ出典内で位置が一致しない綴りを捨てる。
学習用と検証用、試験用への振り分けは、正規化した綴りのハッシュで固定する。
単一出典の表には各 32,000 語、混合の表には出典ごとに 16,000 語を使う。
調査用の生成器は各表の設定を検証用の各 2,000 語で選ぶ。
UTFPatgen は 4 段階の学習設定を固定して使う。
どちらの方式も各出典につき別の 6,000 語で誤分綴と分綴漏れを数える。
前後の最小字数は 2 字ずつとした。
[Wortliste の抽出済みファイル](https://github.com/tondach01/hyph-bench/blob/1afd11e92eac74e6ef59feb891758c5eb6da9270/data/de/wortliste/de_wortliste.wlhamb) ／ [Wiktionary の抽出済みファイル](https://gist.github.com/msiemens/2aac63cf8d1b88c48d33c9c82f8f8e15)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
node "$study/bundled/german-transfer.mjs" "$bench/data/de/wortliste/de_wortliste.wlhamb" \
  "$work/de-wiki.txt" modules/golem-layout/data/hyphenation/hyph-de-1996.pat.txt \
  "$work/german-transfer"
node "$study/bundled/german-transfer.mjs" "$bench/data/de/wortliste/de_wortliste.wlhamb" \
  "$work/de-wiki.txt" modules/golem-layout/data/hyphenation/hyph-de-1996.pat.txt \
  "$work/german-transfer-utfpatgen" "$trainer"
```

各コマンドは照合器の予測を `checks.tsv` に書く。
次のコマンドで、同じ入力を Golem の照合器にも通せる。
`GOLEM_DE_REUSE=1` を付けて上の学習コマンドを実行すると、すでに生成した表を読み直して集計する。
UTFPatgen を使うコマンドを別の出力先で `GOLEM_DE_EXPANDED=1` を付けて実行すると、各表を 10 万語、6 段階で学習し、前回の試験から続く別の 6,000 語ずつで評価する。

```sh
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/german-transfer-utfpatgen" \
  modules/golem-layout/data/hyphenation < "$work/german-transfer-utfpatgen/checks.tsv"
```

### 共通語を足した学習と表の組み合わせ

位置が一致した共通語に、各出典にだけある学習語を最大 13 万語ずつ加え、UTFPatgen を 8 段階で実行する。
この表と 10 万語の試験で作った 3 表の回答、および候補位置の前後の文字を、ロジスティック回帰の入力にする。
回帰の重みの学習に各出典の検証用 5,000 語を使い、採否の閾値を別の各 3,000 語で選ぶ。
閾値は、2 出典それぞれの誤分綴と分綴漏れについて hyph-utf8 に対する件数の比を取り、その最大値が最小のものを選ぶ。
試験には、前の 2 回に続く別の 6,000 語ずつを使う。
最初の集計後、設定を固定したまま、さらに続く 2,500 語ずつを照合する。
正書法の fixture は、単一表の学習語との重複の有無と両表の予測位置を記録する。

```sh
GOLEM_DE_EXPANDED=1 node "$study/bundled/german-transfer.mjs" \
  "$bench/data/de/wortliste/de_wortliste.wlhamb" "$work/de-wiki.txt" \
  modules/golem-layout/data/hyphenation/hyph-de-1996.pat.txt "$work/de-expanded" "$trainer"
node "$study/bundled/german-shared-training.mjs" \
  "$bench/data/de/wortliste/de_wortliste.wlhamb" "$work/de-wiki.txt" \
  modules/golem-layout/data/hyphenation/hyph-de-1996.pat.txt \
  "$work/de-expanded" "$trainer" "$work/de-shared"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/de-shared" \
  modules/golem-layout/data/hyphenation < "$work/de-shared/checks.tsv"
```

`GOLEM_DE_SHARED_REUSE=1` を付けると、生成済みの `shared.pat.txt` を使って回帰と集計をやり直す。
`CheckPatterns.hs` で照合するのは共通語を加えた表と hyph-utf8 の表である。
生成した表は作業先に置き、調査記録には集計と入力のハッシュを残す。

### ドイツ語の分綴位置の補完

前節で生成した単一表と 3 表を使う。
現行表の位置を加える条件、4 表の位置を使う条件、回帰で位置を補う条件を比べる。
前節の試験に使った綴りのほか、試験集合の次の最大 6,000 語と、学習と選択に使っていない検証集合の末尾も採点する。
正書法と Duden の資料は、明示された位置だけを確認する。
回帰の方式は `GOLEM_DE_SHARED_KEEP=1` を指定し、単一表が返した位置を保持したまま追加する。

```sh
upstream=modules/golem-layout/data/hyphenation
node "$study/bundled/german-repair.mjs" \
  "$bench/data/de/wortliste/de_wortliste.wlhamb" "$work/de-wiki.txt" "$upstream/hyph-de-1996.pat.txt" \
  "$work/de-expanded" "$work/de-shared" "$work/de-repair"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/de-shared" "$upstream" < "$work/de-repair/checks.tsv"
mkdir -p "$work/de-repair-native"
cp "$work/de-shared/shared.pat.txt" "$work/de-repair-native/shared.pat.txt"
GOLEM_DE_SHARED_REUSE=1 GOLEM_DE_SHARED_KEEP=1 node "$study/bundled/german-shared-training.mjs" \
  "$bench/data/de/wortliste/de_wortliste.wlhamb" "$work/de-wiki.txt" "$upstream/hyph-de-1996.pat.txt" \
  "$work/de-expanded" "$trainer" "$work/de-repair-native"
```

## フランス語版 Wiktionary の分綴記載

2026 年 12 月 6 日に次の API を照合した。
旧テンプレートの呼び出し元に `transcludedin` がなく、節のソース検索は `totalhits: 0` だった。
公開ダンプ全体は確認していない。

```sh
api=https://fr.wiktionary.org/w/api.php
curl -fsSG "$api" --data-urlencode action=query --data-urlencode format=json \
  --data-urlencode prop=transcludedin --data-urlencode 'titles=Modèle:-césure-' \
  --data-urlencode tinamespace=0 --data-urlencode tilimit=max
curl -fsSG "$api" --data-urlencode action=query --data-urlencode format=json \
  --data-urlencode list=search --data-urlencode srnamespace=0 \
  --data-urlencode 'srsearch=insource:/\{\{[Ss] *\| *(césure|coupure typographique|césure typographique)[ |}]/'
```

### フランス語の綴りの制約と組版例

Lexique 3.82 の `orthosyll` と、LeXiK の `mots` の `orthocode` を使う。
取得した Lexique の TSV の SHA-256 は `310a9f9c27d54611964d119b1087e78cad299aab1fc8c4d03fac15da686e23f8`、LeXiK の Parquet は `5b8c7fd4579dc483842f03dac1f2d12284f6daafd0c99a3bd604c3eb236813b8` である。
LeXiK は信頼度 A、B、R の行を使い、固有名詞を除く。
綴りが 4～64 字の語を小文字と NFC にそろえ、同じ綴りで分綴位置が一致しない場合と組版例の綴りを除く。
同じハッシュで各出典を分け、学習に各 70,000 語、検証と試験に各 4,000 語を使う。
候補の選択には、各出典で誤分綴の 5 倍と分綴漏れを足し、正解位置数で割った値の和を使う。
各組版資料では明示した位置だけを採点し、慎重な組版で避ける位置も負例に含める。
Greffier の `extraordinaire` は OQLF にもあるため、資料ごとに結果を残す。
[Lexique の配布元](https://www.lexique.org/databases/Lexique382/) ／ [LeXiK の配布元](https://huggingface.co/datasets/lecturaworld/lexik) ／ [Le Robert の組版ガイド](https://dictionnaire.lerobert.com/guide/comment-couper-un-mot-en-fin-de-ligne) ／ [Greffier の組版資料](https://fr.wikisource.org/w/index.php?title=Les_R%C3%A8gles_de_la_composition_typographique/C%C3%A9sure&oldid=9365160)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
upstream=modules/golem-layout/data/hyphenation
mkdir -p "$work/fr-orthographic-input"
curl -fsSL https://www.lexique.org/databases/Lexique382/Lexique382.tsv \
  -o "$work/fr-orthographic-input/Lexique382.tsv"
curl -fsSL https://huggingface.co/api/datasets/lecturaworld/lexik/parquet/mots/train/0.parquet \
  -o "$work/fr-orthographic-input/lexik.parquet"
(
  cd "$work/fr-orthographic-input"
  duckdb -c "
    COPY (
        SELECT ortho, orthocode
        FROM read_parquet('lexik.parquet')
        WHERE confiance IN ('A', 'B', 'R')
          AND upos <> 'PROPN'
          AND orthocode IS NOT NULL
    ) TO 'lexik-orthocode.tsv' (DELIMITER '\\t', HEADER FALSE)
  "
)
node --max-old-space-size=4096 "$study/bundled/french-orthographic-transfer.mjs" \
  "$upstream" "$work/fr-orthographic-input" "$work/fr-orthographic" "$trainer"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/fr-orthographic" "$upstream" < "$work/fr-orthographic/checks.tsv"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/bundled/CheckFrenchIntersection.hs" "$work/fr-orthographic" < "$work/fr-orthographic/intersection.tsv"
```

`GOLEM_FR_ORTHOGRAPHIC_REUSE=1` を付けると生成済みの 2 表を使って採点する。
最初の Haskell コマンドは各パターン表、次のコマンドは 2 表の積集合を照合する。

### 歴史的なフランス語の評価表

公開されている `TSIv5n4.tex` の SHA-256 は `429b5ce3e51c5a73c77b369cc15bf8ea6ca84ac1765b3116d289b11102a68ee7` である。
上の学習で作られる 2 表と学習に使った綴りを渡すと、評価表との一致と学習集合との重複を比較できる。
[評価ファイル](https://github.com/mbattyani/cl-typesetting/blob/master/hyphen-patterns/TSIv5n4.tex)

```sh
node "$study/bundled/french-historical.mjs" "$french_reference" "$upstream/hyph-fr.pat.txt" \
  "$work/fr-orthographic/Lexique.pat.txt" "$work/fr-orthographic/LeXiK.pat.txt" \
  "$work/fr-orthographic/Lexique/words" "$work/fr-orthographic/LeXiK/words" \
  "$work/fr-historical" > "$work/fr-historical.json"
```

## ポルトガル語の出典を分けた評価

Porlex v3 は `Porlex_v3` シートの B 列の語形と P 列の正書法の音節区切りを使う。
配布元のブックの SHA-256 は `8d7e93d6e871197e67d9db3e81c80f9a9df40873555a9c7ee122d1f80bcb3dd0` である。
語形が字母だけで、分綴記号を除くと語形に戻る行から、重複を除いた 26,963 語を得る。
もう一方は pat-gen-opt のコミット `0188cb167374ce3d990e7a91c5e64cdfb2c59aca` の `data/pt/wiktionary/pt_enwiktionary.wlh_dis.wlh` である。
試験語が学習に入らないよう、ドイツ語と同じく両出典で重なる語を除き、出典ごとにハッシュで分ける。
最小字数は前 2 字、後ろ 3 字とし、学習と出典別の評価に使う語を 6～50 字に絞る。
設定は二つの検証集合で選び、試験集合は選択に使わない。
正書法協定 Base XX の例は学習、検証と各出典の試験から外し、別に採点する。
CLARIN の Porlex の目録には `MS NC-NoReD-ND` の条件が記載されている。
今回取得した Porlex v3 に固有の配布条件は確認できていないため、原文と Porlex で学習した表は調査の作業先にのみ置く。
[Porlex v3 の配布元](https://www.ler.edulog.pt/texto/porlex) ／ [CLARIN の目録](https://www.clarin.eu/resource-families/porlex) ／ [pat-gen-opt の抽出済み語彙](https://github.com/ondrejsojka/pat-gen-opt/blob/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/pt/wiktionary/pt_enwiktionary.wlh_dis.wlh)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
node "$study/bundled/extract-porlex.mjs" "$work/porlex-v3.xlsx" > "$work/porlex.wlh"
node "$study/bundled/portuguese-transfer.mjs" "$trainer" "$work/porlex.wlh" \
  "$benchmark/data/pt/wiktionary/pt_enwiktionary.wlh_dis.wlh" \
  modules/golem-layout/data/hyphenation "$work/portuguese-transfer"
```

最後のコマンドに `--short-only` を付けると、学習済みの表を読み、5 字の語だけを別に照合する。

### Portal の分綴辞書を照合する

2026 年 12 月 6 日に各文字の先頭ページを取得した。
再取得時は、集計ファイルの `rowsSha256` で抽出された語と位置が同じかを確かめられる。
ページを読むときは、通常の分綴位置、外来語の参考表示、行末分綴に使えない境界を分けて扱う。
[分綴表示の仕様](https://portaldalinguaportuguesa.org/verbos-normas-e-uso/index.php?action=syllables&page=present&template=print)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
mkdir -p "$work/pt-portal-pages"
for letter in a b c d e f g h i j k l m n o p q r s t u v w x y z; do
  curl -fsSG https://www.portaldalinguaportuguesa.org/index.php \
    --data-urlencode action=syllables --data-urlencode act=list \
    --data-urlencode "letter=$letter" --data-urlencode start=0 \
    -o "$work/pt-portal-pages/$letter.html" || exit
done
node "$study/bundled/portuguese-portal-check.mjs" "$work/pt-portal-pages" \
  "$work/porlex.wlh" "$benchmark/data/pt/wiktionary/pt_enwiktionary.wlh_dis.wlh" \
  modules/golem-layout/data/hyphenation "$work/portuguese-transfer" \
  "$work/pt-portal.json" "$work/pt-portal-checks.tsv"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/portuguese-transfer" \
  modules/golem-layout/data/hyphenation < "$work/pt-portal-checks.tsv"
```

### ポルトガル語の 9 段階学習と補正

固定試験と検証用の綴りは前回と同じにし、前回の学習区分の一部を追加試験に割り当てる。
区切りが一致した共通語は学習に使い、両出典の試験から除く。
独立した候補は 9 段階の設定を 3 通り使う。
補正候補では、学習語の正解と hyph-utf8 の予測が異なる位置から前後の文字列を取り出し、位置を加える重み 7 と抑える重み 8 のパターンを作る。
補正数と採用条件を変えた 175 設定から、2 出典の検証語で誤分綴の 5 倍と分綴漏れの合計が最小の設定を選ぶ。
選んだ重みは、同じパターンと位置にある現行の重みとの最大値でまとめ、現行の例外も使う。
Porlex の語と、それを使って学習した表は作業先に置く。

```sh
upstream=modules/golem-layout/data/hyphenation
ptwiki="$benchmark/data/pt/wiktionary/pt_enwiktionary.wlh_dis.wlh"
node "$study/bundled/portuguese-portal-check.mjs" "$work/pt-portal-pages" \
  "$work/porlex.wlh" "$ptwiki" "$upstream" "$work/portuguese-transfer" \
  "$work/pt-portal.json" "$work/pt-portal-checks.tsv" "$work/pt-portal-corpus.json"
node "$study/bundled/portuguese-calibration.mjs" "$trainer" \
  "$work/porlex.wlh" "$ptwiki" "$upstream" "$work/pt-portal-corpus.json" "$work/pt-calibration"
runghc -XOverloadedStrings -XGHC2021 -imodules/golem-layout/src \
  "$study/CheckPatterns.hs" "$work/pt-calibration" "$upstream" < "$work/pt-calibration/checks.tsv"
```

`GOLEM_PT_CALIBRATION_REUSE=1` を付けると、生成済みの 3 表を読み、補正と集計をやり直す。
`CheckPatterns.hs` は補正表を使った予測を確認する。

## 学習と比較

追加語彙から、前回の学習、検証および試験で使った同じ綴りを取り除く。
残った語を固定したハッシュで学習、検証、試験におおむね 8 対 1 対 1 に分ける。
学習には各語彙から最大 70,000 語、検証と試験には最大 4,000 語を使う。

追加語彙だけで学習した候補、前回の語彙も混ぜた候補、混ぜた上で誤分綴をさらに抑える設定の候補を作る。
これらと前回の候補を、前回と追加語彙の検証集合で比較する。
両集合について、誤分綴の 5 倍と分綴漏れの合計を正解位置数で割り、その値の和で一つを選ぶ。
どちらの試験集合も候補を選ぶ過程では参照しない。
最小字数は英語とポルトガル語で前 2 字、後ろ 3 字とし、ほかの対象言語では前後各 2 字とする。
分綴位置を追加、削除する例外辞書は比較元の hyph-utf8 に適用する。

## 再現手順

前回の UTFPatgen の手順を実行し、前回の学習語と検証語、試験語を含む作業ディレクトリを得る。
米国英語、ドイツ語、フランス語とオランダ語の追加語彙の抽出は `extract.mjs` で行う。
イタリア語とポルトガル語の追加語彙は、同梱の抽出手順に従う。
[前回の再現手順](../utfpatgen/README.md#再現)

```sh
study=docs/research/hyphenation-fixtures/pattern-study/bundled
extra=/path/to/extra-wlh
node "$study/extract.mjs" gcide /path/to/gcide-0.54 > "$extra/en-us.wlh"
gzip -dc dewiktionary.jsonl.gz | node "$study/extract.mjs" de-jsonl > "$extra/de.wlh"
bzip2 -dc nlwiktionary.xml.bz2 | node "$study/extract.mjs" nl-xml > "$extra/nl.wlh"
node "$study/extract.mjs" fr-tsv < lexik-orthocode.tsv > "$extra/fr.wlh"
node "$study/romance.mjs" "$extra" "$benchmark" --write
cp "$extra/it-native-extra.wlh" "$extra/it.wlh"
cp "$extra/pt-native-extra.wlh" "$extra/pt.wlh"

node "$study/run.mjs" "$trainer" "$work/retrained" "$work/confirmation" \
  "$work/frozen/gold.json" "$upstream" "$extra" "$work/bundled"
```

`lexik-orthocode.tsv` は LeXiK の `mots` の Parquet から `confiance IN ('A','B','R')`、`upos <> 'PROPN'`、`orthocode IS NOT NULL` を満たす行の `ortho` と `orthocode` をタブ区切りで取り出したものである。
`run.mjs` は前回の語彙を使った作業ファイルにアクセスできる場所から実行する。
`GOLEM_BUNDLED_TAGS` にカンマ区切りでタグを指定すると、指定した言語だけを再現できる。

`romance.mjs` の入力は `it-native.jsonl.gz` と `pt-native.xml.bz2` である。
前者は Kaikki のイタリア語版 Wiktionary の raw データ、後者はポルトガル語版 Wikimedia ダンプを短いファイル名に改めたものである。
二つの追加語彙の出典は Wiktionary の執筆者で、配布条件は CC BY-SA 4.0 である。
[イタリア語のダウンロード元](https://kaikki.org/itwiktionary/rawdata.html) ／ [ポルトガル語のダンプ](https://dumps.wikimedia.org/ptwiktionary/20261201/)

## 組み合わせと単一表への再学習

`combine.mjs` は 4 表の出力を言語に合った方式で組み合わせ、まだ測っていない語で照合する。
`distill.mjs` は 4 表が学習で使った語に組み合わせを適用し、得られた位置を教師データとして単一表を学習する。
どちらも hyph-utf8 を学習には使わない。

### 複数表のキー検索をまとめる試作

`merged-combination.mjs` は同じキーから元の表ごとの重みを取り、4 表を別々に照合したときと同じ位置を返すか検査する。
意図的に全表を一つの最大重みにまとめた場合の不一致も数える。
入力は pat-gen-opt のコミット `0188cb167374ce3d990e7a91c5e64cdfb2c59aca` のオランダ語とイタリア語の Wiktionary 語彙である。
[オランダ語の入力](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/nl/wiktionary) ／ [イタリア語の入力](https://github.com/ondrejsojka/pat-gen-opt/tree/0188cb167374ce3d990e7a91c5e64cdfb2c59aca/data/it/wiktionary)

```sh
study=docs/research/hyphenation-fixtures/pattern-study
for tag in it nl; do
  node "$study/bundled/merged-combination.mjs" "$tag" \
    "$benchmark/data/$tag/wiktionary/${tag}_wiktionary.wlh_dis.wlh" \
    "$work/$tag-combination-merged.json"
done
```

### 組み合わせの再現と単一表への再学習

```sh
node "$study/combine.mjs" it "$work/retrained" "$work/frozen/gold.json" \
  "$work/bundled" "$extra/it.wlh" "$upstream" "$work/it-combination"
node "$study/distill.mjs" it "$trainer" "$work/retrained" "$work/bundled" \
  "$work/it-combination" "$upstream" "$work/it-distilled"
runghc -XGHC2021 -XOverloadedStrings -imodules/golem-layout/src \
  "$study/../CheckPatterns.hs" "$work/it-distilled" "$upstream" \
  < "$work/it-distilled/it.check.tsv"
```

オランダ語も同じ手順で `nl` を指定する。
単一表の中間設定の試験は、`combine.mjs` に `GOLEM_HYPH_BLIND_OFFSET=4000`、`distill.mjs` に `GOLEM_HYPH_DISTILL_NL_PROFILE=middle` を指定し、どちらも別のディレクトリに出力する。
