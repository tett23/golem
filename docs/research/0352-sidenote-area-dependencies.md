# root [ADR 0352](../adr/0352-prove-pagination-in-lean.md): 傍注の領域と脚注の区切り線

## 対象と範囲

この文書は、版面の横に置く傍注の領域と、脚注の前の区切り線が占める行数を求める計算を対象とする。
基準は `7e3bbc0907407352c64ecd9acb38ce77304a5114` と、この文書と同じ変更に含める `SidenoteArea.lean` である。
Lean 4.7.0 で、公開一般定理 5 本の証明と公理の依存を確認した。
[root ADR 0352](../adr/0352-prove-pagination-in-lean.md) 全体の実装は未完了である。

本体では、[LayoutSpec.hs の pageGeometry](https://github.com/tett23/golem/blob/7e3bbc0907407352c64ecd9acb38ce77304a5114/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L189-L205) が、版面を求めた後に傍注の領域を置く。
傍注の領域は版面と同じ高さで、side が left なら版面の左に、right なら右に、outside ならノドと反対の側に、gap だけ離して置く（[195 行](https://github.com/tett23/golem/blob/7e3bbc0907407352c64ecd9acb38ce77304a5114/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L195)）。
縦組みの版面、段組みの版面、ページからはみ出す傍注の領域は G07001 になる。
続いて、[separatorLines](https://github.com/tett23/golem/blob/7e3bbc0907407352c64ecd9acb38ce77304a5114/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L330) が区切り線の行数を求める（[208 行](https://github.com/tett23/golem/blob/7e3bbc0907407352c64ecd9acb38ce77304a5114/modules/golem-layout-spec/src/Golem/LayoutSpec.hs#L208)）。
前後のアキがどちらもなければ 1 行で、あれば、アキと線の太さの和から行の間の空き（行送りと文字の大きさの差）を除いた長さを、行送りで切り上げて割った数と 1 の大きいほうである。
区切り線の length が段の長さを超える指定も G07001 になる。
モデルは、版面を前の増分の [版面の計算](0352-page-area-dependencies.md) の `Rect` で受け取り、寸法を sp にした後の整数で書く。
罫線、柱、隠しノンブルの検査は、この増分の対象外である。

## 定理と公理

公開定理は次の五つで、完全名は次の名前に `SidenoteArea.` を付けたものである。

| 定理 | 位置 | 前提と結論 |
| --- | --- | --- |
| `root_adr0352_i5_sidenote_beside` | [42 行](../../experiments/pagination-proof/SidenoteArea.lean#L42) | 傍注の領域は版面と同じ高さと上下の位置を持ち、版面の左または右に gap だけ離れてある。outside の傍注は、ノドが右のページでは版面の左に、ノドが左のページでは右にある。 |
| `root_adr0352_i5_sidenote_mirror` | [58 行](../../experiments/pagination-proof/SidenoteArea.lean#L58) | 見開きで版面をノドから置くとき、奇数と偶数のページの outside の傍注の領域は、左端の位置の和に領域の幅を足すとページの幅になる鏡像で、上下の位置が等しい。 |
| `root_adr0352_i5_separator_fewest` | [68 行](../../experiments/pagination-proof/SidenoteArea.lean#L68) | 行送りが正でアキが一方でもあれば、区切り線の行数は 1 以上で、その行数の行送りが必要な長さを収め、1 行少なければ収めない。 |
| `root_adr0352_i5_separator_plain` | [100 行](../../experiments/pagination-proof/SidenoteArea.lean#L100) | アキがなければ、区切り線は 1 行を占める。 |
| `root_adr0352_i5_sidenote_on_page` | [109 行](../../experiments/pagination-proof/SidenoteArea.lean#L109) | G07001 にならない傍注の領域は、横組みの一段の版面の横にあり、奇数と偶数のページのどちらでもページの中にある。 |

切り上げの割り算は Haskell の `div` と同じく負の側へ丸める割り算から作るので、必要な長さが負や 0 でも 1 行になる。
`#print axioms` の結果では、`root_adr0352_i5_separator_plain` は公理に依存せず、`root_adr0352_i5_sidenote_beside` は `propext` だけに依存し、ほかの三定理は標準三公理 `propext`、`Classical.choice`、`Quot.sound` に依存する。
新しいソースに `sorry`、`admit`、`axiom`、`partial`、`unsafe` はなく、`check.sh` の検査がこれを確かめる。

```mermaid
flowchart LR
  P[placeOn] --> B[sidenote_beside]
  P --> M[sidenote_mirror]
  A[PageArea.areaOn] --> M
  N[need] --> F[separator_fewest]
  D[Int.emod_add_ediv] --> F
  S[separatorLines] --> F
  S --> PL[separator_plain]
  O[PageArea.overflow] --> OP[sidenote_on_page]
```

## 検証と再現

[SidenoteAreaBoundary.lean](../../experiments/pagination-proof/SidenoteAreaBoundary.lean) は、閉じた境界 360 件と一般定理の適用 2 件を持ち、手元で 1 秒ほどで終わる。
境界は、三つの side、二つの綴じ方、奇数と偶数のページ、幅と gap が 0 の場合を含む 48 件の傍注の位置と、12 件の G07001 の条件と、300 件の区切り線の行数である。
区切り線の境界は、行送りと文字の大きさが等しい場合と実際の sp の大きさを含み、アキの有無、0、行の間の空きにちょうど収まる長さと一つ超える長さを組み合わせる。
期待値は本体の式から別に書き、`decide` で比べる。
期待値を一つ書き換えた境界は失敗した。

Lean のモデルに入れた三つの変異は、すべて検査で失敗した。
outside の傍注をノドの側に置く変異と、区切り線の行数を切り捨てで求める変異は、定理の証明が失敗し、境界だけで比べてもそれぞれ 16 件、128 件が失敗した。
必要な長さから行の間の空きを除かない変異は、定理の証明が通り、境界の 30 件だけが失敗した。
`root_adr0352_i5_separator_fewest` は必要な長さを `need` として受け取るので、`need` の式は境界と比較だけが確かめる。

本体との比較は [SidenoteAreaFonts.hs](../../experiments/pagination-proof/SidenoteAreaFonts.hs) で行う。
この比較は、横組みと縦組み、四つの綴じ方と位置の決め方、一段と二段の版面に、17 種類の傍注の指定と 97 種類の区切り線の指定を組み合わせた 26384 の style.toml を作る。
傍注と区切り線を除いた style.toml の版面を本体で求め、それをモデルに渡し、両方を加えた style.toml の本体の結果と比べる。
比べた 11388 件すべてが一致し、1764 件が版面になり、9624 件が G07001 になった。
版面になったもののうち、1176 件が傍注を持ち、1584 件がアキのある区切り線を持つ。
length のない区切り線と、左右固定で side のない傍注を書いた 11200 件は、style.toml の読み取りが G03006 で拒否した。
傍注と区切り線を除いても版面にならない 3796 件は比べていない。
本体の golem-layout-spec に一時的に入れた三つの変異は、比較がすべて拒否した。
ノドが左のページで outside の傍注をノドの側に置く変異、区切り線の行数を切り捨てで求める変異、段の長さと等しい区切り線を拒む変異である。
変異は golem-layout-spec をソースから読んで確かめ、比較の後に本体のソースを元に戻し、コミットに含めていない。
比較は、`-Wall` での型検査の警告が 0 件で、hlint 3.10 の指摘も 0 件だった。

```sh
LEAN_PATH=<olean の場所> lean experiments/pagination-proof/SidenoteArea.lean
RUNGHC=<プロジェクトのパッケージを読む runghc> \
  sh experiments/pagination-proof/check-built-first-ids.sh \
    experiments/pagination-proof/SidenoteAreaFonts.hs
```

## 証明の穴と残る接続

対象の新しいソースに `sorry`、`admit`、`sorryAx` はなく、公理の依存にも証明の穴は現れなかった。
五定理は、傍注の領域が版面の小口の側に gap だけ離れて並び、区切り線がそれを収める最少の行数を占めることを示す。
罫線、柱、隠しノンブルの検査、回した図版を置くページの選び方、配置後の全 `Built` との接続は、この増分の完了範囲に含めない。
