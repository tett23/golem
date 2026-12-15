# ADR 0711: 赤字のイベントの JSON の形と、検査の読み直しを決める

Status: accepted-pending

## 文脈

[root ADR 0678](0678-redline-preflight.md) は、未解決の赤字と反映を確かめられない提案が残る入稿を止めると決めた。
0678 は、チケットを [Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md) と同じ版 1 の JSON で読むと書く（0678 の 26 行目）。
しかし、0246 が示すのは疑似コードの型で、JSON のキーの名前と、各種別の変更の中身のキーは決まっていない。
また、0678 の 23 行目は、チケットを「検査のキャッシュキーに加える」と書くが、Golem のプリフライトには結果のキャッシュが無い。

0678 の実装（PR #1578）は、これらを実装の側で決めた。
Aleph にはまだ赤字のチケットの実装が無く、照合に使う共通の試験データも無い。
この ADR は、Golem が読む形を決め、Aleph の実装ができたときに照合する手順を決める。

## 調査した事項

- [Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md) の型は `Change = Create(State) | Revise(Text) | Respond(Reply) | Assign(Text|null) | Apply(before,after,old,new) | Resolve(Text) | Reject(Text) | Reopen(Anchor) | Shift(Anchor) | Confirm(Anchor, reason) | Merge(State)` と `Event = {id, redline_id, actor: Person, at, parents, change}` である（aleph の docs/adr/0246-redline-tickets.md の 153〜167 行目）。`Event` に種別の欄は無い。
- Golem は、イベントの欄 `id`、`redline_id`、`type`、`actor`（オブジェクト）、`at`、`change`（オブジェクト）、`parents`（64 桁の小文字の 16 進の配列）を必須にする（[`Redlines.hs` の 207〜218 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-preflight/src/Golem/Preflight/Redlines.hs#L207-L218)）。`type` は 11 種である（同 149 行目）。
- 各種別が `change` から読む欄は、同 245〜258 行目にある。create は `change` の全体を初期の状態とし、revise は `suggestion_text`、respond は `reply`、assign は `assignee`、apply は `new`、reopen、shift、confirm は `anchor`、merge は `state` を読む。resolve と reject は欄を読まない。Aleph の型の `Apply` の `before`、`after`、`old` と、`Resolve` と `Reject` の文は読まない。
- 親の数は、create が 0、merge が 2 以上で昇順、ほかは 1 である（同 233〜236 行目）。
- confirm は、`change.reason` と `actor.id` が空でなく、`change.anchor.exact` が今の `exact` と等しいときに確かめたとする（同 327〜331 行目）。
- `.golem/redlines/` の中の、拡張子が `.json` でないファイル、リンク、ディレクトリ、読めないファイルは G09116 になる（[`Driver.hs` の 1066 行目](https://github.com/tett23/golem/blob/fc1aea70ddb38a9aa0da7d05731ee6e82b3f5171/modules/golem-driver/src/Golem/Driver.hs#L1066)、`Redlines.hs` の 384 行目、docs/specifications.md の 13328 行目）。
- プリフライトには結果のキャッシュが無く、チケットを毎回読み直す（docs/specifications.md の 13333 行目）。

## 実装すること

### イベントの形

Golem は、イベントを上の調査のとおりの欄を持つ JSON のオブジェクトとして読む。
[Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md) の `Change` の構成子の名前を小文字にしたものを `type` に置き、構成子の引数を `change` のオブジェクトに置く。
各種別が読む `change` の欄は、上の調査の一覧のとおりとする。
Golem が判定に使わない欄（`Apply` の `before` など）は、あっても無視する。

### Aleph との照合

この形は、Aleph の実装ができるまでの仮の取り決めである。
Aleph がチケットを書くようになったら、Aleph の書いたチケットを共通の試験データとして両方のリポジトリに置き、Golem が同じ判定をすることを確かめる（0678 の A1）。
形が食い違ったら、新しい ADR で Golem か Aleph のどちらかに合わせる。
それまで、0678 は `accepted-pending` のままにする。

### 検査の読み直し

Golem のプリフライトには結果のキャッシュが無いので、0678 の「検査のキャッシュキーに加える」は、プリフライトのたびにチケットを読み直すことで満たす。
プリフライトに結果のキャッシュを入れるときは、チケットの一覧と中身のハッシュをキーに入れる。

### 想定外のファイル

0678 は、想定外のファイルを赤字なしとみなさないと決めた（0678 の 21 行目）。
この ADR は、その「想定外のファイル」を、`.golem/redlines/` の中の拡張子が `.json` でないファイルと決め、ファイルごとに G09116（確かめられない赤字）を出す。
Aleph の書きかけの一時ファイルである場合もあり、中身を確かめられないからである。

## 実装しないこと

- Aleph の側の実装と試験データ。
- プリフライトの結果のキャッシュ。

## 型とデータ構造

```text
Event = {id: Text, redline_id: Text, type: EventType, actor: {id: Text, …},
         at: Text, parents: [Hex64], change: Object}
EventType = create | revise | respond | assign | apply | resolve | reject
          | reopen | shift | confirm | merge
```

## 不変条件

- I1: `type` が 11 種のどれでもないイベントを含むチケットは、確かめられない赤字（G09116）になる。
- I2: 親の数が種別の決まり（create は 0、merge は 2 以上で昇順、ほかは 1）に合わないイベントを含むチケットは、G09116 になる。
- I3: `.golem/redlines/` の拡張子が `.json` でないファイルごとに、G09116 がちょうど一つ出る。
- I4: 同じプロジェクトで二度プリフライトを走らせ、間でチケットを変えたとき、二度目の判定は変えた後のチケットに従う。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `type` が `delete` のイベント | G09116 | I1 |
| 親が二つの revise | G09116 | I2 |
| 親が降順の merge | G09116 | I2 |
| `.golem/redlines/a.json.tmp` | G09116 | I3 |
| 一度目は未解決、二度目の前に resolve を足す | 二度目は止めない | I4 |

## 受けいれ条件

- A1: Aleph が書いたチケットを共通の試験データとして Golem に置き、Golem の判定が Aleph の判定と一致する（Aleph の実装ができた後に確かめる）。

## テスト設計

`modules/golem-preflight/test/RedlinesSpec.hs` に `root_adr0711_i1_unknown_type` と `root_adr0711_i2_parents` を、`modules/golem-driver/test/RedlinesSpec.hs` に `root_adr0711_i3_other_files` と `root_adr0711_i4_reread` を足す。
既存のテストのうち同じ性質を確かめるものは、この番号に付け直す。
A1 は、Aleph の実装ができたときに `root_adr0678_a1_crosscheck` として書く。

## トレードオフ

Aleph より先に形を決めるので、Aleph の実装と食い違えば、どちらかを直す ADR が要る。
`.json` でないファイルで入稿を止めると、関係の無いファイルを置いただけでも止まる。

## 参考文献

- [root ADR 0678](0678-redline-preflight.md)
- [Aleph ADR 0246](https://github.com/tett23/aleph/blob/main/docs/adr/0246-redline-tickets.md)
