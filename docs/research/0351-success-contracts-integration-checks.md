# root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md): 成功から導く条件と変換の増分の統合

## 対象と基準

基準は main `d013e6d638751e85e9a152d86d9a9b94a21d208d` である。
未公開の四増分を別の worktree で合わせ、各 checkpoint を元の専用ブランチに保った。
製品、公開 IR、SDK、CI の構成、予算とコミット済み ADR の本文は変更しない。
全 Haskell AST、原稿位置、回復と診断、評価と通常 fmt の一般往復は未完了である。
root [ADR 0351](../adr/0351-prove-parser-formatter-round-trips.md) 全体の状態は変えない。

| 増分 | 保存した checkpoint | 一般定理 | 境界 | 依存の記録 |
| --- | --- | ---: | ---: | --- |
| 単一識別子から変数パスの全 payload の非空性 | `f5dc3dae1c6afdcd64200748e9ad1519f9092bb1` | 14 | 14 | [単一識別子](0351-exprident-payload-nonempty-proof-dependencies.md) と [全要素](0351-varpath-all-nonempty-proof-dependencies.md) |
| 識別子の先頭と後続の字句条件 | `a77f4e070` | 3 | 10 | [字句条件](0351-identifier-lexical-proof-dependencies.md) |
| PosArg から同入力の子と変換値への接続 | `e2c24e5299d16452e16774f28317eb46dfaa4012` | 5 | 5 | [位置引数](0351-posarg-lowering-proof-dependencies.md) |
| Eq の成功から等号一文字と token の形 | `d6b97dfead45a204cc442f0a07508dd0e7b9225a` | 2 | 4 | [等号](0351-eq-capture-proof-dependencies.md) |

一般定理は公開九本と private 15 本の計 24 本である。
境界の 33 式には一般適用と閉じた有限の例の両方があり、33 本の一般定理を追加したという意味ではない。
対象の Lean は本文と境界を合わせて 16 モジュールである。
生成された補助定理、公理、論理参照と実行用の宣言の違いは、各記録の範囲のままである。
全対象の論理 closure の新しい和集合や、Haskell 本体との一般対応をここで主張しない。

## 合成と既存入力の保持

README の節の追加と `test.mjs` の登録と集計に競合があった。
元の非空性、字句条件、PosArg と Eq の全ての検査器を残し、節も全て残して解消した。
16 個の Lean ソースと五つの検査器は、各専用 worktree の checkpoint と全て byte 一致した。
対応する 21 個の SHA は `/private/tmp/golem-0351-success-contracts-source-manifest-nov29.json` に保存した。

新しい五つの import、呼び出し、表示と件数への加算だけを取り除くと、既存の `test.mjs` は基準 main と byte 一致した。
既存試験の入力や成否条件を減らして合成したものではない。
新しい五つの検査器は、それぞれ一回ずつ呼び出し、正例と変異の件数へ一回ずつ加算する。
合成した `test.mjs` の SHA は `b52ce236da3bb62b5a05360519f9846aec89da270920a36c2a08f5ad4319eef0` である。
各依存記録中の `test.mjs` は、それぞれ明記した checkpoint のスナップショットであり、この合成後の版とは区別する。

単一識別子と全要素を合わせた前段の全ローカル検査は、`1da88077214949009098816731daa09dd92ecc03` で実終了コード 0 となった。
151 規則、未対応ゼロ、152 正例モジュール、406 変異、16 metadata 対照と 167 本体 parser 例を含む。
native 104 件、引数 60 件と runner 四件も成功し、skip は全てゼロで、実行前後の 260 入力の SHA は一致した。
字句条件の checkpoint `a77f4e070d9de2af39d9f21837175642b5d16ce7` の全ローカル検査も実終了コード 0 となった。
151 規則、未対応ゼロ、152 正例モジュールと 406 変異、metadata 16 件と本体 parser 167 例、native 104 件、引数 60 件と runner 四件を含み、skip は全てゼロだった。
実行前後の 259 入力の SHA は全て一致した。
これらの前段の成功を、合成後の全ローカル検査の成功として数えない。

## 合成後の全検査

合成したソースの checkpoint `203bb5fd347935f13e7b38b01b50c5df486063f5` で、全ローカル検査の実終了コードは 0 となった。
151 規則全て、未対応ゼロ、162 正例モジュール、411 変異、16 metadata 対照と 167 本体 parser 例を検査した。
ローカル専用の native 104 件、引数 60 件と runner 四件も成功し、全て skip はゼロだった。
開始前に固定したソースと読み取り専用の plan、package DB、CLI の計 273 入力の SHA は、終了後も全て一致した。
全検査のログは `/private/tmp/golem-0351-success-contracts-full-nov29.log`、入力の SHA は同じ接頭辞の `frozen-inputs-nov29.json` と `post-hashes-nov29.log` に保存した。
Lean の成否、変異と本体の有限照合はローカルで先に確認し、既存 CI の結果と計測は別に記録する。
新しい証明専用の workflow や GHC の依存は追加していない。

```sh
export PATH=/Users/tett23/.ghcup/ghc/9.10.3/bin:$PATH
export LEAN=/Users/tett23/.elan/toolchains/leanprover--lean4---v4.7.0/bin/lean
export PEG_HS=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/pg-cl-0.1.0.0-d6f17192/bin/peg-hs
export CABAL_PLAN=/private/tmp/golem-0479-main-integration-dist/cache/plan.json
export GHC_PACKAGE_DB=/Users/tett23/.cabal/store/ghc-9.10.3-fe9c/package.db
export GOLEM=/private/tmp/golem-0479-0483-cli-artifact/golem
sh experiments/parser-fmt-proof/check-local.sh
```

PEG は pin `4b4adc7046a14d18c8eec711f18dbcaa9b059cca` に対応する。
PEG のバイナリーとは独立に native の GHC が選ばれるため、PATH も GHC 9.10.3 に固定する。
既存のローカル専用の九つの観測器とその必須実行を保ち、CI がこれらの新しい成功を検証済みという意味にはしない。
全対象の Haskell AST と fmt の一般証明へ、有限照合の結果を広げない。
