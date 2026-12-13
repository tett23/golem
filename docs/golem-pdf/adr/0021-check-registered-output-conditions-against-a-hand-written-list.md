# ADR 0021: 出力インテントの登録を、手で書いた参照名の一覧に照らす

Status: accepted-pending

## 文脈

PDF/X-4 の出力インテントは、`RegistryName` に `http://www.color.org` を書くと、ICC の特性化データの登録簿にある印刷条件を指す。
このとき `OutputConditionIdentifier` は、登録簿の参照名でなければならない（ISO 15930-7:2010 の 6.4.2.1）。

[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) は、メンテナーの判定の決定 D-026 に従い、この照合を次のように決めた。

- ICC の登録簿の写しを、版と SHA-256 で固定する。
- `OutputConditionIdentifier` が写しの参照名と一致するかを、ファイルの規則にする（台帳の X4-IDX-6.4.2.1-11）。
- [golem-pdf ADR 0018](0018-make-golem-pdf-x-4-output-pass-its-own-checks.md) のコードの一覧（Golem の書き出しが登録簿にあると扱う印刷条件）の各印刷条件が、写しにあることを golem-pdf のテストで確かめる。

しかし、写しは作れない。
ICC の利用規約が、サイトの資料をほかの計算機環境に複製することと、自動の道具でサイトを使うことを禁じているためである（「調査した事項」）。
登録簿には、版も、一覧のファイルも無い。

この ADR は、写しの代わりに、参照名の一覧を台帳に手で書き、検査器をその一覧に照らす形に変える。
一覧は登録簿の一部だけを載せる。
一覧に無い参照名は、登録簿にあるかを確かめられないので、判定不能にする。
この ADR は、判定の決定 D-026 も改める。

## 調査した事項

### ICC の利用規約と登録簿のページ

2026-12-08 に、[ICC の利用規約](https://www.color.org/terms-of-service/) と [登録簿のページ](https://registry.color.org/cmyk-registry/) を読んだ。

- 利用規約は、2026-01-01 に改めた版である。
- 利用規約は、サイトの資料をほかのサイトや計算機環境に複製することを、目的によらず禁じている。
- 利用規約は、ICC の書面の同意なしに、ロボットなどの自動の道具でサイトを使うことを禁じている。
- 登録簿のページは、約 60 の印刷条件を HTML の表で並べる。
  一覧の CSV、XML、PDF は無い。
  一覧の版や日付も書かれていない。

### 今の検査器と書き出し

調べたのは main の 29e7ce1d0 である。

- 検査器は、`RegistryName` と `OutputConditionIdentifier` を PDF のテキスト文字列として復号してから比べる（[Color.hs#L54-L56](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Color.hs#L54-L56)）。
- 検査器は、`RegistryName` と識別子の組が `knownRegistered` に無いとき、規則 `output-condition-registry` を未検査にする（[Color.hs#L63-L65](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Color.hs#L63-L65)）。
  `knownRegistered` は、URL が `http://www.color.org` で、識別子が `JC200103`、`FOGRA39`、`CGATS TR 001` のどれかのときだけ真を返す（[Color.hs#L82-L86](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Color.hs#L82-L86)）。
  そのため、`http://www.color.org` でない `RegistryName` は、識別子によらず未検査になる。
  識別子が無いか、テキスト文字列でないときは、この規則の指摘を出さない。
- この三つが登録簿の参照名であることは、確かめていない。
  仕様書は、三つの参照名を「登録を確認できる」と書いている（`docs/golem-pdf/specifications.md` の 111 行）。
- 未検査の `output-condition-registry` は、どれも台帳の X4-IDX-6.4.2.1-11 に対応づき、上限の文言でなければ理由は「読めない」になる（[Check.hs#L112-L129](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Check.hs#L112-L129)）。
- 理由の種類は、コードでは実行が要る、`鍵が要る`、リソースの上限を超えた、読めない、の四つである（[Check.hs#L92](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Check.hs#L92)）。
  [golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) は、同じ四つを「静的な判定と上限」の節と I7 で定める（I7 の語は「資源の上限を超えた」）。
  「読めない」の定義は、規格が違反と決めていない構造かストリームを、検査器が解釈できないもの、である。
- 検査器は、指摘の無い行でも、完全な実装の一覧 `complete` に無い行を「読めない」の判定不能にする（[Validate.hs#L170-L180](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Validate.hs#L170-L180)）。
  X4-IDX-6.4.2.1-11 は `complete` に無い（[Validate.hs#L195-L217](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/X4/Validate.hs#L195-L217)）。
- 書き出しは、`outputConditionEntries` の中の束縛 `registeredConditions` にある `JC200103` だけを登録簿にあると扱い、`RegistryName` を書く（[Writer.hs#L748-L759](https://github.com/tett23/golem/blob/29e7ce1d0787b92ffb13f7afdfaf85ec7b657fcb/modules/golem-pdf/src/Golem/Pdf/Writer.hs#L748-L759)）。

### 台帳と判定の決定

- 台帳の X4-IDX-6.4.2.1-11 の合格の条件は、識別子が「版と SHA-256 で固定した ICC の特性化データの登録簿の写しにある参照名のどれかと、文字列として一致する」ことである。
  失敗の例は「写しに無い (Japan Web Coated (Ad)) のような名前」である（`docs/golem-pdf/x4-ledger/index-gap-rules.tsv` の 22 行）。
- 台帳の X4-INTENT-05 は、`RegistryName` の値が `http://www.color.org` であることを合格の条件とし、別の URI への置き換えを失敗の例とする（`docs/golem-pdf/x4-ledger/iso-file-rules.tsv` の 15 行）。
  その備考は「登録の有無は X4-IDX-6.4.2.1-11 で写しに照らす」である。
- 判定の決定 D-026 は、登録簿の写しを版とハッシュで固定し、ファイルの規則にすると決めた（`docs/golem-pdf/research/pdf-x-4-final-decisions.md` の 122 行）。
  台帳の `decisions.tsv` の 27 行は、D-026 を X4-IDX-6.4.2.1-11 と X4-INTENT-05 に写している。
- [golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) は、台帳と判定の決定が食い違うときは判定の決定を正とし、A1 で食い違いを許さない。
- 台帳を固定する golem-pdf の ADR（[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) の A3）は、まだ無い。

## 実装すること

### 参照名の一覧

ICC の登録簿の参照名の一覧を、台帳の新しい表 `docs/golem-pdf/x4-ledger/icc-registry-names.tsv` に手で書く。
列は「参照名」「確かめた日付」の二つとする。
確かめていない参照名の「確かめた日付」は `未確認` とする。

一覧には、参照名だけを書く。
登録簿の説明や特性化データは書かない。
参照名は、PDF の `OutputConditionIdentifier` に書く印刷条件の名前であり、規格が PDF に書くことを求める識別子である。
一部の参照名を書くことは、登録簿の資料の複製に当たらないと判断した（推論であり、ICC には問い合わせていない）。
一方で、登録簿の全件を書き写すことは、一覧という資料の複製に当たるおそれがあるので、しない。

一覧に載せる参照名は、次のとおりである。

- Golem の書き出しが登録簿にあると扱う印刷条件（今は `JC200103`）。
- メンテナーがブラウザで登録簿のページを見て、参照名が登録簿にあることを確かめたもの。
- A1 を満たすまでの間、今の検査器の `FOGRA39` と `CGATS TR 001`。

メンテナーが確かめて登録簿に無かった参照名は、一覧から除く。
一覧を自動の道具で作ったり、登録簿のページを自動の道具で取得したりしない。

検査器は、一覧をコードの一覧として持つ。
`limits.tsv` と同じく、コードの一覧と台帳の表が一致することを CI で確かめる。
一覧が台帳にあるので、一覧を変えると台帳の SHA-256 の一覧も変わり、[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) の I5 と I9 の形が保たれる。

書き出しの一覧 `registeredConditions` と検査器の一覧は、トップレベルの定義にし、定義したモジュールから公開する。

### 検査器の判定

`GTS_PDFX` の出力インテントの登録を、次のように判定する。
識別子と `RegistryName` は、今と同じく、PDF のテキスト文字列として復号した後の文字列で比べる。

- `RegistryName` が `http://www.color.org` で、識別子が一覧にあれば、X4-IDX-6.4.2.1-11 は適合である。
- `RegistryName` が `http://www.color.org` で、識別子が一覧に無ければ、X4-IDX-6.4.2.1-11 は判定不能で、理由の種類は新しい種類「登録簿の一覧に無い」である。
- `RegistryName` が `http://www.color.org` で、識別子が無いかテキスト文字列でなければ、X4-IDX-6.4.2.1-11 は非該当である。
  識別子の誤りは、今と同じく識別子の規則が報告する。
- `RegistryName` が無ければ、X4-IDX-6.4.2.1-11 は非該当である。
- `RegistryName` が `http://www.color.org` でない値なら、X4-INTENT-05 の違反である（台帳の失敗の例のとおり）。
  X4-IDX-6.4.2.1-11 は非該当である。

X4-IDX-6.4.2.1-11 は、適用の条件（`RegistryName` が `http://www.color.org` で、識別子がテキスト文字列であること）のもとで、完全な実装として `complete` に足す。

### 判定不能の理由「登録簿の一覧に無い」

「読めない」は、検査器がファイルの構造かストリームを解釈できないことを指す。
参照名が一覧に無いことは、ファイルを解釈できたうえで、検査器の知識が足りないという別の原因である。
そのため、「読めない」にまとめず、新しい理由の種類にする。

- コードの理由の型 `Reason` の最後に構成子を足し、語は「登録簿の一覧に無い」とする。
- この理由は検査器の結果だけに出し、台帳の状態の列には書かない。
  X4-IDX-6.4.2.1-11 の状態は `確定` のままである。
- `scripts/ci/x4-ledger.sh` の理由の一覧には、`Ledger.hs` と同じく、この語を足す。
- golem-preflight の `unchecked-reason` と、[golem-cli ADR 0010](../../golem-cli/adr/0010-golem-validate-pdf-x4.md) の JSON の理由にも、この語が出る。

### 台帳と判定の決定

- X4-IDX-6.4.2.1-11 の合格の条件、失敗の例、備考を、この ADR に合わせて書き直す。
  合格の条件は「識別子が、台帳の ICC の登録簿の参照名の一覧にある」とし、一覧に無いときは「登録簿の一覧に無い」の判定不能とすることを備考に書く。
- X4-INTENT-05 の備考の「写しに照らす」を、一覧に照らす形に書き直す。
- `decisions.tsv` の D-026 の行と、`docs/golem-pdf/research/pdf-x-4-final-decisions.md` の D-026 の記述（122 行と 226 行）を、この ADR の決定に改める。
- 台帳の行の識別子は変えない。
- 台帳を固定する ADR（[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) の A3）の前の変更なので、固定を移すことはない。

### [golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) の変更

採択のとき、[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) のステータスに、次の要素を足す。
[golem-pdf ADR 0017](0017-determine-complete-pdf-x-4-file-conformance.md) は `accepted-pending` なので、遷移先は `superseded-pending` である。

```json
{"part":"実装すること の 判定する範囲","by":["docs/golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md"],"kind":"replace"}
{"part":"実装すること の 静的な判定と上限","by":["docs/golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md"],"kind":"supplement"}
{"part":"不変条件 の I7","by":["docs/golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md"],"kind":"supplement"}
{"part":"テスト設計","by":["docs/golem-pdf/adr/0021-check-registered-output-conditions-against-a-hand-written-list.md"],"kind":"replace"}
```

- 「判定する範囲」の、登録簿の写しを版と SHA-256 で固定する決定を、この ADR の一覧に照らす決定で置き換える。
- 「静的な判定と上限」の理由の種類と I7 に、「登録簿の一覧に無い」を足す。
- 「テスト設計」の、コードの一覧の各印刷条件が写しにあることを確かめるテストを、書き出しの一覧の各印刷条件が検査器の一覧にあることを確かめるテストで置き換える。

[golem-pdf ADR 0018](0018-make-golem-pdf-x-4-output-pass-its-own-checks.md) は変えない。
ICC の登録簿の一覧を外から読み込まない決定は、そのまま保つ。

### 仕様書とロードマップ

- `docs/golem-pdf/specifications.md` の判定不能の理由に「登録簿の一覧に無い」を足し、登録の照合が台帳の一覧に照らすことを書く。
- `docs/golem-pdf/specifications.md` の、三つの参照名は登録を確認できるとする文を、一覧の参照名とメンテナーが確かめた日付を示す文に改める。
- `docs/roadmap.md` の「ICC の登録簿の写しを版と SHA-256 で固定し」の項目を、この ADR の項目に置き換える。
- `docs/roadmap.md` の「手で確かめる項目」に、一覧の参照名を登録簿のページで確かめる項目（A1）を足す。

## 実装しないこと

- 登録簿の写しを作らない。リポジトリの外にも置かない。
- 登録簿のページを自動の道具で取得しない。
- 登録簿の全件を一覧に載せない。
- 一覧に無い参照名を違反にしない。
- ICC に複製の許可を求めない。求めるかは、全件が要るようになったときに決め直す。

## 不変条件

- I1: `RegistryName` が `http://www.color.org` で、識別子が一覧にある出力インテントでは、X4-IDX-6.4.2.1-11 は適合であり、プリフライトは規則 `output-condition-registry` の指摘を出さない。
- I2: `RegistryName` が `http://www.color.org` で、識別子が一覧に無い出力インテントでは、X4-IDX-6.4.2.1-11 は判定不能で、理由の種類は「登録簿の一覧に無い」である。
- I3: `RegistryName` が無い出力インテントでは、識別子によらず、X4-IDX-6.4.2.1-11 は非該当である。
- I4: 書き出しが登録簿にあると扱う印刷条件は、どれも検査器の一覧にある。
- I5: 識別子は、PDF のテキスト文字列として復号した後の文字列で一覧と比べ、大文字と小文字だけが違うものも、前後に空白があるものも、一覧に無いものとして扱う。
- I6: `RegistryName` が `http://www.color.org` でない値の出力インテントでは、X4-INTENT-05 は違反で、X4-IDX-6.4.2.1-11 は非該当である。
- I7: 検査器のコードの一覧と、台帳の `icc-registry-names.tsv` の参照名の集まりは等しい。

境界の入力は次のとおりである。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `RegistryName` が `http://www.color.org`、識別子が `JC200103` | 行 11 は適合 | I1 |
| `RegistryName` が `http://www.color.org`、識別子が UTF-16BE のテキスト文字列で書いた `JC200103` | 行 11 は適合 | I1, I5 |
| `RegistryName` が `http://www.color.org`、識別子が `Japan Web Coated (Ad)` | 行 11 は判定不能、理由は「登録簿の一覧に無い」 | I2 |
| `RegistryName` が `http://www.color.org`、識別子が `jc200103` | 行 11 は判定不能、理由は「登録簿の一覧に無い」 | I2, I5 |
| `RegistryName` が `http://www.color.org`、識別子が `JC200103 `（末尾に空白） | 行 11 は判定不能、理由は「登録簿の一覧に無い」 | I2, I5 |
| `RegistryName` が `http://www.color.org`、識別子が無い | 行 11 は非該当、識別子の規則が違反 | I3 |
| `RegistryName` が無く、識別子が `Japan Web Coated (Ad)`、`Info` がある | 行 11 は非該当 | I3 |
| `RegistryName` が `http://example.com`、識別子が `JC200103` | X4-INTENT-05 は違反、行 11 は非該当 | I6 |
| 書き出しのコードの一覧のすべての印刷条件 | 検査器の一覧にある | I4 |
| 台帳の表と検査器の一覧 | 同じ参照名の集まり | I7 |

表の「行 11」は X4-IDX-6.4.2.1-11 を指す。

## 受けいれ条件

- A1: 一覧のすべての参照名について、メンテナーがブラウザで登録簿のページを見て、登録簿にあることを確かめ、確かめた日付を `icc-registry-names.tsv` と `docs/audits/` の記録に書いた。

## テスト設計

I1 から I3、I5、I6 は、golem-pdf のテストで、出力インテントを持つ PDF を fixture として作り、検査器を直に呼んで確かめる。
I4 は、golem-pdf のテストで、書き出しの一覧と検査器の一覧を比べる。
I7 は、`limits.tsv` と同じく、golem-pdf のテストか CI のスクリプトで、台帳の表とコードの一覧を比べる。
二つの一覧は、どちらも製品の経路で使う定義なので、定義したモジュールから公開してテストから呼ぶ（[root ADR 0495](../../adr/0495-no-src-code-only-for-tests.md)）。
テストの名前は `golem-pdf ADR 0021 I<番号>: …` とする。

A1 は手で確かめる。
メンテナーが登録簿のページをブラウザで開き、一覧の参照名を一つずつ探す。
エージェントは、この確かめをしない。

## トレードオフ

- 一覧を一部に限るので、一覧に無い登録済みの印刷条件は判定不能になり、検査器の結論は「ファイルの要件に適合」にならない。
  利用者が使う印刷条件が増えたら、一覧に足して確かめる。
- 一覧に無い参照名を違反にすれば、判定の決定 D-026 の厳しい側の決定に近い。
  しかし、一覧が登録簿の一部である以上、登録済みの印刷条件を誤って不適合と言うことになる。
  厳しい側の読み方は、規格の読み方が分からないときの決まりであり、検査器が知らないことを違反にする決まりではない。
- 判定不能の理由に新しい種類を足すと、理由を読む箇所（JSON の出力、プリフライトの `unchecked-reason`、台帳の検査）も直すことになる。
  それでも、原因の違う判定不能を「読めない」にまとめないほうがよい。
- `FOGRA39` と `CGATS TR 001` を、確かめるまで一覧に残すので、A1 を満たすまでは、確かめていない参照名が適合になりうる。
  一覧から外せば厳しいが、今の検査器より判定不能が増える。
  A1 を早く満たすことで、この間を短くする。
- 登録簿の全件を書き写せば、一覧に無い参照名を違反にできる。
  しかし、全件の書き写しは一覧という資料の複製に当たるおそれがあり、登録簿が変わるたびの見直しも要るので、選ばない。

## 参考文献

- ICC, Terms of Service, https://www.color.org/terms-of-service/
- ICC, CMYK Characterization Data registry, https://registry.color.org/cmyk-registry/
- `ISO 15930-7:2010, Graphic technology — Prepress digital data exchange using PDF — Part 7: Complete exchange of printing data (PDF/X-4) and partial exchange of printing data with external profile reference (PDF/X-4p) using PDF 1.6`
