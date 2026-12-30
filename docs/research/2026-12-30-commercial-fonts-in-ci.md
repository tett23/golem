# 商用フォントの本を CI で組むときの使用許諾と方法（2026-12-30）

## 概要

商用フォントを使う本は、手元の Mac で入稿用の PDF を組み、CI では OFL のフォントによる検査だけを行うのがよい（私見、確信度は高い）。
費用がかからず、商用フォントのファイルを CI に置かずに済むからである。

Adobe Fonts のフォントを GitHub の用意する runner に置く方法は、規約に反すると読める。
規約は、同期されたフォントのファイルを写したり移したりすることと、他人へ配ることを禁じている（[A1]の 3.4(E)）。
公式の FAQ も、サーバーへのインストールを認めていない（[A2]）。
Adobe Fonts の本を組みたいときの選択肢は、同じ書体のライセンスを権利元から別に買うか、書体を替えることである。

自分の Mac を GitHub Actions の runner にする方法（self-hosted runner）なら、紙面は手元と同じになる。
ただし、許されるかはフォントごとに異なり、はっきり許す条項は、Monotype Fonts の契約を除いて見つからなかった。
公開リポジトリでは、フォークからの PR が手元の Mac で任意のコードを動かせるので使えない（[G2]）。

調べた使用許諾で、CI に当たる使い方がどう扱われるかを次の表に示す。
「不明」は、条項を読んでも決まらず、権利者への問い合わせが要ることを示す。

| フォント | GitHub の用意する runner | 自分の Mac の self-hosted runner | サーバー用の契約 |
| --- | --- | --- | --- |
| Adobe Fonts | 不可と読める | 不明。Golem で使うこと自体にも疑いがある | Adobe Fonts には無い。権利元から買う |
| Morisawa Fonts | 不可と読める | 不明 | ある。1 書体で年 165,000 円から |
| LETS（フォントワークスなど） | 不可と読める | 不可と読める | フォントワークス、Monotype、モトヤは新規販売を終了 |
| SCREEN ヒラギノ | 不可と読める | 不明 | ある。2 書体で年 105,600 円から |
| macOS 付属 | Linux は不可と読める。macOS は不明 | 不明だが、禁じる条項は見つからない | 無い |
| Monotype Fonts | 契約による | 契約による | 契約に含みうる |

Golem の側では、二つの問題が見つかった。

- 代わりのフォントで組んだ PDF が、入稿用と同じ名前で書きだされ、プリフライトも通る。
- `style.toml` に書いたフォントの SHA-256 が違っていても、PDF のビルドは止まらない。[root ADR 0718](https://github.com/tett23/golem/blob/main/docs/adr/0718-carry-the-requested-font-in-missing-font-diagnostics.md) と仕様書に反する不具合である。

この文書は規約を読んだ結果のまとめであり、法的助言ではない。

## 範囲と方法

対象は、Adobe Fonts、Morisawa Fonts、LETS、SCREEN ヒラギノ、macOS 付属フォント、Monotype Fonts である。
使用許諾は、2026-12-30 に権利者のサイトで原文を読んだ。
条文は引用せず、要旨と条番号で示す。
原文に当たれなかったものは「確かめられなかったこと」に挙げる。

Golem の機能は、コミット [`cc8fc6813`](https://github.com/tett23/golem/tree/cc8fc681345cb9bacc69579641dc775da17720e1) の仕様書とソースで確かめた。
実行には、手元の golem 0.1.0-rc4（`3422a7ce4`）を使った。

規約が禁じる方法は、できない根拠だけを書き、手順は書かない。

## 使用許諾

### Adobe Fonts

Adobe Fonts の規約は、文書を作ることと、閲覧や印刷のためにフォントを埋め込むことを許す（[A1]の 3.1(A)）。
FAQ によれば、商用の本や PDF も作れ、解約した後も埋め込み済みの PDF を使える（[A2]）。
したがって、手元で組んだ PDF を CI に渡して検査することに、フォントの埋め込みの点で妨げは見つからない。

一方、フォントのファイルの扱いは厳しい。
規約の 3.4(E) は、次のことを禁じている（[A1]）。

- 自分のサーバーなどからフォントを提供すること（(1)）
- 他人が使える形で配ること（(2)、(3)）
- 保護の仕組みを回避すること（(5)）
- Adobe が置いた場所からファイルを写す、移す、消すこと（(7)）
- 同期したフォントを他人と共有すること（(9)）

FAQ は、サーバーへのインストールと InDesign Server での利用も認めていない（[A2]）。
契約は一人ずつで、ライセンスは共有できない（[A3]）。

自分の Mac の self-hosted runner については、名指しする条項が見つからなかった。
自分の Mac で自分の本を組むだけなら許諾の範囲に見えるが、push を受けて動く runner が「サーバー」とみなされるおそれがある。

Golem には、CI より手前の問題もある。
Golem はプロジェクトの中のファイルだけを読み、システムのフォントを探さない（[仕様書「フォント」](https://github.com/tett23/golem/blob/cc8fc681345cb9bacc69579641dc775da17720e1/docs/specifications.md#フォント)）。
プロジェクトの外を指すシンボリックリンクも、G03279 のエラーになる。
そのため、Adobe Fonts を Golem で使うにはファイルをプロジェクトへ写すことになり、手元だけの利用でも 3.4(E)(7) に触れるおそれがある。

### Morisawa Fonts

Morisawa Fonts のデスクトップの規約は、一つのアカウントで同時に使える機器を 1 台とし、指定のアプリによる認証を求める（[M1]の 5 条、11 条）。
ネットワーク上のサーバーとして働く機器に入れてクライアントから使うことは禁じている（9 条 5)）。
サブセットの埋め込みは許す（6 条 3)）。
書面の承諾なしに、業務委託先のアカウントへ使用権を与えることはできない（8 条 1)）。

サポートの記事は、手元の Mac などの上で動く仮想環境を認め、サーバー上の仮想環境を認めていない（[M2]、検索結果の抜粋で確認）。
GitHub の用意する runner は後者に当たると読める。
self-hosted runner は名指しされておらず、「不明」とした。

サーバー用の契約には、モリサワのサーバーフォントライセンスがある（[M3]、[M4]）。
製品ページは社内の自動組版を用途の例に挙げ、対応する環境に Linux を含む。
契約は 1 サービスごとで、1 年ごとに更新する。
価格は、和文 1 書体が年 165,000 円、10 書体が年 385,000 円である（税込）。
契約書はサーバーを証明書で指定し、クライアントの操作で作られたデータを出力することを許す（1 条、2 条）。
使い捨ての runner を指定サーバーにできるか、push で始まる組版が「クライアントの操作」に当たるかは不明である。

### LETS

LETS は、フォントワークスや Monotype などの書体を使える Monotype 株式会社のサービスである。
ユーザーライセンスの 6 条は、サーバーへのインストールを禁じる（[L1]）。
同じ条は、AI やスクリプトなどの自動処理でコンテンツを自動生成することも、利用者自身が始めた場合を含めて禁じる。
CI での組版はこれに当たると読めるので、self-hosted runner も「不可と読める」とした。

この条項が、手元で `golem build` を手で動かすことまで含むかは分からない。
含むなら、LETS の書体は CI に限らず Golem で使えない。

PDF への埋め込みにも確かめる点がある。
4 条が許すのは、編集できず、商用でない電子文書への埋め込みである。
電子書籍のように対価を得て公衆に配る文書は、これに含まれない。
紙の印刷物は、商用でも作って配れる。
ただし、印刷所へ渡す入稿用の PDF をどう扱うかは不明である。

サーバーライセンスは、フォントワークス LETS、Monotype LETS、モトヤ LETS の新規販売が終わっている（[L2]）。
今買えるのは、イワタ、YOON、方正である。

### SCREEN ヒラギノ

SCREEN のデスクトップの規約は、フォントを入れる機器の台数で許諾を数える（[H1]の 1 条、2 条）。
サブセットを埋め込んだ PDF は作れ、販売もできる（2 条 9、10）。
第三者への譲渡と再許諾は禁じ、クライアントに使わせるためにサーバーへ入れることも禁じる（4 条、5 条 9）。
FAQ は、サーバーでの利用には別のライセンスが要るとする（[H2]）。

フォントをファイルとして持てるので、Golem とは組み合わせやすい。
self-hosted runner にする Mac を許諾の台数に含めれば条件に合いそうに見えるが、サーバーでの利用とみなされるかは不明である。

サーバーライセンスは、クラウドの仮想の OS を一つで 1 台と数える（[H3]の 1 条 13）。
価格は、社内用の 2 書体が 1 台につき年 105,600 円である（税込、[H4]）。
対応する OS は Windows Server と RHEL で、導入には CD ドライブが要る。
使い捨ての runner には合わず、常に動かすサーバーを置くことになる。

### macOS 付属フォント

macOS の使用許諾は、macOS を動かしている間に、付属のフォントで表示と印刷をすることを許す（[P1]の 2E）。
埋め込みは、フォントの側の埋め込みの制限が許すときに限る。
macOS を動かしていない Linux の runner へ写すことは、この範囲に入らないと読める。

手元の macOS 27.0（26A428）で OS/2 テーブルの `fsType` を読むと、ヒラギノ明朝 ProN とヒラギノ角ゴシック W3 は、どちらも編集可能な埋め込みを許す値（`0x8`）だった。
`fsType` は埋め込みの可否を示すだけで、CI で使ってよいかは示さない。

自分の Mac の self-hosted runner で組むことを禁じる条項は見つからなかった。
ただし、Golem に渡すためにファイルをプロジェクトへ写すことが 2E に収まるかは不明である。

### Monotype Fonts

Monotype Fonts の契約は、版と注文書によって条件が変わる（[T1]）。
今の標準の条件では、許諾された利用者だけがアクセスするサーバーにフォントを入れられ、プログラムからのアクセスも想定されている（Company Desktop License、2.B）。
クラウドに置くときは、許諾された利用者のほかがダウンロードできないようにすることが条件である。
有償で公衆に配る電子文書には、別のライセンスが要る。

調べた中では CI に最も合う条項だが、会社向けの契約であり、価格は公開されていない。

### GitHub に置くこと

デスクトップ用のフォントを、リポジトリ、secret、キャッシュ、成果物に置く方法は勧められない。
どの置き場所でも、フォントの複製を手元のマシンの外に作り、GitHub の runner に入れることになるからである。

置き場所ごとの性質も妨げになる。

- **リポジトリ**：読める人の全員にフォントを配ることになる。
- **secret**：上限が 48 KB で、和文のフォントは入らない（[G4]）。暗号化してリポジトリに置く案内もあるが、runner で復号して使う点は変わらない。
- **キャッシュ**：読み取りの権限がある人は PR から読め、フォークの PR も元のブランチのキャッシュを読める（[G3]）。
- **成果物**：HTML と EPUB を `fonts = "embed"` で作ると、フォントのファイルが出力に入る。

GitHub の規約にも注意が要る。
用意された runner は、リポジトリのソフトウェアプロジェクトの制作、試験、配備、公開と関係のない用途に使えない（[G1]）。
本の組版がこれに当たるかは、フォントの種類によらず不明である。

## 方法の比較

有望な順に並べる。
順位は私見である。

| 方法 | 使用許諾 | 紙面の一致 | 費用 | 手間 |
| --- | --- | --- | --- | --- |
| 1. 手元で組み、CI は PDF を検査する | 問題が最も小さい | 一致する | 0 円 | PDF を毎回渡す |
| 2. CI は代わりのフォントで組む | OFL なら問題ない | 一致しない | 0 円 | 設定を一つ足す |
| 3. 本文のフォントを OFL に替える | OFL なら問題ない | 一致する | 0 円 | 組みなおしと校正 |
| 4. 自分の Mac を runner にする | フォントごとに確認が要る | 一致する | 0 円 | Mac の管理と安全の対策 |
| 5. サーバー用の契約を買う | 契約の範囲で使える | 同じ版の書体なら一致する見込み | 年 10 万円から | 契約とサーバーの管理 |

### 手元で組み、CI は検査する

入稿用の PDF を手元で組み、CI ではその PDF を検査する。
CI に渡るのはサブセットを埋め込んだ PDF だけになる。
ただし、手元で組むこと自体に疑いがあるフォントでは、先に権利者へ確かめる必要がある。
Adobe Fonts はファイルを写すこと、LETS は自動処理の禁止、LETS と Monotype Fonts は商用の電子文書の条項が問題になる。

弱点は、PDF が古い原稿から作られていても気づけないことである。
`golem build --source-map` が書く `layout-map.json` には、入力ごとの SHA-256 と PDF の SHA-256 が入っている（[仕様書「組版結果と原稿の対応表」](https://github.com/tett23/golem/blob/cc8fc681345cb9bacc69579641dc775da17720e1/docs/specifications.md#組版結果と原稿の対応表)）。
CI でこの値をリポジトリの原稿と比べれば、古い PDF を見つけられる見込みがある。
照合する道具はまだ無く、試していない。

### CI は代わりのフォントで組む

出版プロファイルを使えば、フォントだけを差し替えて組める。
次の設定を本の `style.toml` とは別のファイルに書き、`--publication` で渡す。

```toml
version = 1

[selection]
role = "ci"

[profiles.ci]
kind = "role"
fonts = { body = { ja = "ci-fonts/NotoSerifJP-Regular.otf", latin = "ci-fonts/SourceSerif4-Regular.otf" } }
```

```sh
golem build --target pdf --profile prod --publication pub/ci/p.toml
```

このファイルは、入稿用のプロファイルとは別のフォルダに置く。
入力を固定する `publication.lock.json` がプロファイルと同じフォルダに書かれ、同じフォルダで別のプロファイルを使うと G03423 で止まるためである。

この方法で確かめられるのは、記法の誤り、リンク切れ、画像の欠けなど、フォントに左右されない検査である。
行分割、改ページ、はみ出しは確かめられない。
字の欠けも、代わりのフォントについての結果しか得られない。

紙面がどれほど変わるかを、欧文のフォントだけを替えて測った。
和文だけの段落と和欧混植の段落を 8 個ずつ並べ、行頭の位置が基準と同じ行を数えた。

| 欧文のフォント | ページ数 | 和文だけの行（うち行頭が同じ） | 和欧混植の行（うち行頭が同じ） |
| --- | ---: | ---: | ---: |
| Source Serif 4（基準） | 8 | 57（57） | 57（57） |
| Source Sans | 8 | 57（57） | 57（9） |
| Source Code Pro | 9 | 57（57） | 65（9） |

Source Sans では、ページ数も行数も基準と同じなのに、混植の行の 57 行のうち 48 行で行頭が変わった。
ページ数が同じでも、紙面が同じとは言えない。
和文のフォントを替えた場合は測っていない。

### 本文のフォントを OFL に替える

これから作る本なら、初めから OFL のフォントを選ぶのが最も簡単である。
手元と CI で同じファイルを使え、公開リポジトリでも PDF の全体を組める。
すでに校正した本では、行分割が変わるので校正をやりなおすことになる。

### 自分の Mac を runner にする

非公開のリポジトリに限れば、紙面の一致する PDF を CI から得られる。
権利者の確認が取れたときに選べる方法である。
macOS 付属フォントと SCREEN ヒラギノは、フォントの認証や自動処理の禁止が見つからないので、ほかより見込みがある（私見、確信度は中くらい）。

公開リポジトリでは使わない。
GitHub も、self-hosted runner を非公開のリポジトリに限るよう勧めている（[G2]、[G5]）。
非公開でも、読み取りの権限がある人の PR が Mac を侵すおそれは残る。
協力者がいるリポジトリでは、push や手動の実行だけで動かし、PR では動かさないようにする。

### サーバー用の契約を買う

モリサワと SCREEN の契約なら、サーバーでの組版を許諾の範囲に入れられる。
一人で数冊を作る用途には費用が重い。
多くの本を続けて出すか、複数人の組版を一か所に集めるときに見合う。

## Golem、ktav、Aleph の今の動き

次の動きを、`golem new` で作った小さな本で確かめた。

| 試したこと | 結果 |
| --- | --- |
| フォントのファイルが無い本の `golem check` | G08002 で失敗する |
| フォントのファイルが無い本の PDF のビルド | G08002 で失敗する |
| 同じ本の HTML、EPUB、Markdown のビルド | 成功する |
| 代わりのフォントのプロファイルを使った PDF のビルド | 成功し、ふだんと同じ `build/pdf/<名前>.pdf` に書く |
| その本の `golem preflight --publication` | エラー 0 件で成功する |
| `golem check --publication` | このオプションは無い |
| `ja-sha256` に違う値を書いた PDF のビルド | 成功し、PDF を書く |
| 同じ値で、フォントを同梱する HTML のビルド | G08021 で失敗する |

商用フォントのファイルを置かないだけでも、HTML と EPUB の検査は CI でできる。
どちらも既定ではフォントのファイルを使わないためである。

SHA-256 の不一致を PDF のビルドが見逃す原因は、診断の集め方にある。
[`Driver.hs`](https://github.com/tett23/golem/blob/cc8fc681345cb9bacc69579641dc775da17720e1/modules/golem-driver/src/Golem/Driver.hs#L1065-L1087) は PDF でも SHA-256 を比べるが、その結果を PDF の診断に加えていない。
既存のテストは、不一致を HTML のビルドでだけ確かめている。
実行したのは rc4 で、`cc8fc6813` ではソースを読んで同じ形であることを確かめた。

書体の取り違えは、リポジトリの [`scripts/ci/pdf-fonts.sh`](https://github.com/tett23/golem/blob/cc8fc681345cb9bacc69579641dc775da17720e1/scripts/ci/pdf-fonts.sh) でも見つけられる。
PDF に入っている書体の名前を読み、渡した一覧に無い書体があれば失敗する。
これは Golem の開発用のスクリプトで、配布物には入っていない。

ktav は、`pdf-subset` や `epub-bundle` などの用途ごとにフォントの許可を確かめる（[root ADR 0592](https://github.com/tett23/golem/blob/main/docs/adr/0592-use-ktav-font-permissions-in-standalone-builds.md)）。
許可には、どのマシンで組むかを書く欄が無い。
手元での使用を許可した記録が、CI での使用の許可に見えるおそれがある。

本を CI で組む仕組みとしては、公式の Docker イメージと、Aleph が GitHub Actions の設定を作る機能が決まっている（[root ADR 0677](https://github.com/tett23/golem/blob/main/docs/adr/0677-publication-ci-image.md)、実装待ち）。
この ADR は再配布を許されたフォントを前提とするので、商用フォントの本には、この文書の方法 1 か 2 を組み合わせることになる。

## 足りない機能

ここに挙げるのは私見であり、決定ではない。

| 機能 | 理由 | 確信度 | 外れる条件 |
| --- | --- | --- | --- |
| PDF のビルドで SHA-256 の不一致を止める | 決定済みの動きと違う | 高い | なし |
| 代わりのフォントで組んだ PDF に印を付け、入稿用のプリフライトで止める | 今は入稿用の PDF と見分けられない | 高い | CI の PDF を捨て、成果物にも残さない運用なら要らない |
| `golem check --publication` | 代わりのフォントでの検査に PDF のビルドが要る | 中くらい | ビルドの時間が問題にならないなら急がない |
| `layout-map.json` と原稿の照合 | 方法 1 で古い PDF を見つける | 中くらい | 手元で組んですぐ入稿するなら要らない |
| 許す書体の一覧をプリフライトで確かめる | 書体の取り違えを配布物だけで見つける | 中くらい | 上の印で足りるなら要らない |
| ktav の許可に使用する環境を書く | 手元の許可と CI の許可を分ける | 低い | 規約の確認を人が別に記録するなら要らない |
| Aleph が Adobe Fonts のファイルについて注意を出す | 写すことが規約に触れるおそれを知らせる | 低い | Adobe が問題ないと答えたなら要らない |

印は、出力先を `build/pdf` から分ける、PDF のメタデータに書く、紙面に透かしを入れるの三つが考えられる。
出力先を分けるだけでは、ファイルを移したときに見分けられなくなる。
プリフライトで止めるには、PDF か `layout-map.json` に残る印が要る。

## 権利者に確かめること

使う予定のある書体の分だけ問い合わせればよい。

- **Adobe**
  - 契約者本人の Mac で、push を受けて自動で組むことは許されるか。
  - フォントのファイルをパスで読む組版ソフトで、Adobe Fonts を使えるか。
- **モリサワ**
  - Morisawa Fonts を、契約者本人の Mac の自動処理で使えるか。
  - サーバーフォントライセンスで、使い捨ての仮想環境を指定サーバーにできるか。
- **Monotype（LETS）**
  - 6 条の自動処理の禁止は、組版ソフトを手で動かすことを含むか。
  - 印刷所へ渡す PDF と、販売する電子書籍の PDF に埋め込めるか。
- **SCREEN**
  - 契約者本人の Mac の self-hosted runner は、サーバーでの利用に当たるか。
- **Apple**
  - 付属フォントのファイルを、同じ Mac の中の作業フォルダに写して組版に使えるか。
- **GitHub**
  - 本の原稿を組むことは、用意された runner を使ってよい用途に当たるか。

## 確かめられなかったこと

- Morisawa Fonts の仮想環境についての記事は、検索結果の抜粋だけを読み、本文を開けなかった。
- LETS のサーバーライセンスと Monotype Fonts の価格は公開されておらず、分からなかった。
- 商用の和文フォントと字幅が同じ OFL のフォントは、検索では見つからなかった。無いと確かめたわけではない。
- 和文のフォントを替えたときの行分割の変化は測っていない。
- self-hosted runner での組版は試していない。

## 参考文献

どれも一次資料で、2026-12-30 に参照した。

- [A1]Adobe、[Adobe Fonts Product Specific Terms](https://wwwimages2.adobe.com/content/dam/cc/en/legal/servicetou/Adobe-Fonts-Product-Specific-Terms-en_US-20241007.pdf)、2024-10-07 発効。
- [A2]Adobe、[Font licensing](https://helpx.adobe.com/fonts/web/font-licensing/font-licensing.html)、2026-03-27 更新。
- [A3]Adobe、[General Terms of Use](https://www.adobe.com/legal/terms.html)、2025-10-03 発効。
- [M1]モリサワ、[Morisawa Fonts デスクトップの使用許諾](https://policies.morisawafonts.com/eula/fonts/desktop/)、2026-05-26 更新。
- [M2]モリサワ、[仮想環境での利用についての記事](https://support.morisawafonts.com/hc/ja/articles/10827268393241)
- [M3]モリサワ、[サーバーフォントライセンスの契約書](https://www.morisawa.co.jp/products/fonts/msfl/data/MSFL_EULA_20250301.pdf)、2025-03-01 版。
- [M4]モリサワ、[サーバーフォントライセンス](https://www.morisawa.co.jp/products/fonts/msfl/)
- [L1]Monotype、[フォントワークス LETS の使用許諾](https://lets.fontworks.co.jp/fontworks/license)。[Monotype LETS の使用許諾](https://lets.fontworks.co.jp/monotype/license) にも、自動処理を禁じる同じ条項がある。
- [L2]Monotype、[サーバーライセンス](https://lets.fontworks.co.jp/services/server-license)
- [H1]SCREEN、[デスクトップの使用許諾](https://hiragino.screen.co.jp/licenses/desktop-license/licenses)
- [H2]SCREEN、[サーバーでの利用についての FAQ](https://hiragino.screen.co.jp/support/faq/55)
- [H3]SCREEN、[サーバーライセンスの使用許諾](https://hiragino.screen.co.jp/licenses/server-license/licenses)、2023 年 6 月版。
- [H4]SCREEN、[サーバーライセンス](https://hiragino.screen.co.jp/licenses/server-license)
- [P1]Apple、[macOS 27 の使用許諾](https://www.apple.com/legal/sla/docs/macOSGoldenGate.pdf)
- [T1]Monotype、[License and Service Terms](https://www.monotype.com/terms-and-conditions)
- [G1]GitHub、[GitHub Terms for Additional Products and Features](https://docs.github.com/en/site-policy/github-terms/github-terms-for-additional-products-and-features)、2026-08-27 発効。
- [G2]GitHub、[Secure use reference](https://docs.github.com/en/actions/reference/security/secure-use)
- [G3]GitHub、[Dependency caching reference](https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching)
- [G4]GitHub、[Using secrets in GitHub Actions](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets)
- [G5]GitHub、[Adding self-hosted runners](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners)
