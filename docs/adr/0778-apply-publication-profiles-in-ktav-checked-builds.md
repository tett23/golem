# ADR 0778: ktav で確かめるビルドでも出版プロファイルを読む

Status: accepted-pending

## 文脈

出版プロファイルは、本ごとや作業ごとに判型、体裁、フォントを選ぶ TOML のファイルで、`golem build --publication FILE` で指定する（[root ADR 0664](0664-publication-profiles.md)）。
Golem は、解決した入力を同じディレクトリの `publication.lock.json` に固定し、次のビルドで今の入力と比べる。
フォントの使用を確かめてから成果物を書くビルドは二つあり、この ADR では [root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) と同じ名前で呼ぶ。
どちらにも当たらない `golem build` は「確かめないビルド」と呼ぶ。

- 許可を経るビルド: `golem build --font-approval --staging-dir DIR`。フォントの計画を出し、呼び出し側が許可してから作業先に書く（[root ADR 0591](0591-build-with-externally-approved-font-inputs.md)）。
- ktav で確かめるビルド: `--check-font-licenses` か、`manifest.toml` の `check = "ktav"` で選ぶ。同じ計画の各フェイスを ktav に問い合わせてから `build/` に書く（[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md)）。

しかし、ktav で確かめるビルドは `--publication` を黙って無視し、指定と違う判型とフォントの成果物を `build/` に書く。
この ADR は、ktav で確かめるビルドにも出版プロファイルを読ませることを決める。

## 調査した事項

コードは `c2393f890` を読み、[8b67d9a7a](https://github.com/tett23/golem/commit/8b67d9a7a99b7aa81cbea145d421d487b136ce85) をビルドした golem を動かした。
使った出版プロファイルは、判型を A5 から 148 mm × 200 mm に、本文のフォントを `fonts/SourceSansPro-Regular.otf` から `fonts/Alt.otf`（中身は同じ）に変える。
ktav には、すべてを許す偽物を使い、問い合わせの引数を記録した。

| `--target pdf` に足した `--publication` | 確かめないビルド | 許可を経るビルド | ktav で確かめるビルド |
| --- | --- | --- | --- |
| 存在しないファイル | G03420、終了コード 1 | G03420、終了コード 1、計画なし | 終了コード 0、PDF を書く |
| 存在しないフォントを指す | G03422、終了コード 1 | G03422、終了コード 1、計画なし | 終了コード 0、PDF を書く |
| `publication.lock.json` と食い違う | G03423、終了コード 1 | G03423、終了コード 1、計画なし | 終了コード 0、PDF を書く |
| 正しいファイル | 148 mm × 200 mm の PDF | 計画のフォントは `Alt.otf` | A5 の PDF。`SourceSansPro-Regular.otf` を問い合わせ、`publication.lock.json` を書かない |

- 存在しないファイルの結果は、`--check-font-licenses` と `check = "ktav"` で同じだった。手元の `golem 0.1.0-rc4` でも、`check = "ktav"` で同じだった。
- 許可を経るビルドが書いた PDF、`pages.json`、`publication.lock.json` は、確かめないビルドのものとバイト列が等しかった。`approved: false` を返すと、作業先は空のままで、`publication.lock.json` は残った。
- `--snapshot-stdin` は、`check = "ktav"` の有無によらず、`--publication` との組を終了コード 2 で拒んだ。

原因は、CLI が `--publication` を読む処理を、確かめないビルドの側にだけ置いていることである（[Main.hs:525-529](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/modules/golem-cli/app/Main.hs#L525-L529)）。
ktav で確かめるビルドの側は、ビルドのオプション `BuildOptions` を別に組み立て、ファイルの読み方 `optFiles` を渡さない。

これは意図した仕様ではない。
[root ADR 0664](0664-publication-profiles.md) の I2 は、未解決の参照か素材の不一致があれば組版を始めないと決めている。
[root ADR 0664](0664-publication-profiles.md) にも、[root ADR 0592](0592-use-ktav-font-permissions-in-standalone-builds.md) にも、仕様書にも、ktav で確かめるビルドを除く記述は無い。

`golem build` のほかのオプションも、確かめないビルドと一つずつ比べ、食い違いは二つだった。
`--source-map` は動かした golem では黙って無視されたが、[root ADR 0773](0773-write-the-source-map-in-font-checked-builds.md) を実装した golem では同じ `layout-map.json` を書いた。
`--galley` では、反対に ktav の検査のほうが行われない。
この食い違いは [root ADR 0777](0777-check-galley-fonts-with-ktav.md) が扱う。
`--target` の 7 種類、`--profile`、`--marks`、`--no-notices`、`--verbose`、`--format` では、成果物と diagnostics のバイト列が等しく、`--timings` はどちらも計測のファイルを書いた。

## 実装すること

- `golem build` は、`--publication` の読み込みと固定した入力の照合を、確かめないビルドと ktav で確かめるビルドのどちらでも、組版と ktav の呼び出しより前に行う。失敗すれば、G03420 から G03423 のどれかを出して終了コード 1 で終わる。
- `BuildOptions` は一か所で組み立て、確かめないビルドの `build` と、ktav で確かめるビルドの `buildWithKtav` に同じ値を渡す。計画、ktav への問い合わせ、公開前の入力の再確認は、どれも出版プロファイルを解決した `style.toml` に基づく。
- `publication.lock.json` が無ければ、確かめないビルドと同じく、組む前に書く。その後で ktav がフォントを拒んでも消さない。このファイルは入力の記録であって成果物ではなく、許可を経るビルドでも拒まれた後に残るためである。
- `docs/specifications.md` の「単体ビルドのフォント許諾」の節に、出版プロファイルを解決した後のフォントを問い合わせることを書く。「出版プロファイル」の節には、フォントを確かめる二つのビルドでも同じに読むことと、フォントが拒まれても `publication.lock.json` が残ることを書く。

## 実装しないこと

- 許可を経るビルドと `--snapshot-stdin` の `--publication` の扱いを変えること。どちらも黙って無視してはいない。
- ゲラを ktav の検査に通すこと。[root ADR 0777](0777-check-galley-fonts-with-ktav.md) が、`--publication` の扱いも含めて決める。

## 不変条件

- I1: 出版プロファイルを解決できないか、固定した入力と食い違うとき、ktav で確かめるビルドは、確かめないビルドと同じ diagnostics と終了コード 1 で終わる。ktav を呼ばず、`build/` と `publication.lock.json` を変えない。
- I2: ktav で確かめるビルドが問い合わせるフェイスの集合は、許可を経るビルドが同じ引数で出す計画の `fonts` のフェイスの集合と等しい。
- I3: ktav で確かめるビルドが成功したとき、選んだターゲットの成果物と `publication.lock.json` は、確かめないビルドが同じ引数で書くものとバイト列が等しい。
- I4: ktav が一つでも拒めば、終了コードは 0 でなく、`build/` は前とバイト列が等しい。`publication.lock.json` は、確かめないビルドが書くものとバイト列が等しい。
- I5: `--publication` の無い ktav で確かめるビルドは、ktav への問い合わせ、成果物、diagnostics がこの変更の前と等しく、`publication.lock.json` を書かない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| `--publication` が無い | 今と同じ | I5 |
| 存在しないファイル、空のファイル、存在しないフォントを指すファイル | G03420 か G03422 で止まり、ktav を呼ばない | I1 |
| 層を一つも選ばないファイル | プロジェクトの `style.toml` で組み、`publication.lock.json` を書く | I2, I3 |
| 判型とフォントを変えるファイル | 変えた後のフォントを問い合わせ、変えた判型で組む | I2, I3 |
| `publication.lock.json` が今の入力と一致する | 成功し、`publication.lock.json` は変わらない | I3 |
| 固定した後に、フォントのファイルが一バイト増えた | G03423 で止まり、ktav を呼ばない | I1 |
| ktav が、変える前のフォントだけを拒む | 成功する | I2, I3 |
| ktav が、変えた後のフォントを拒む | G08126 で止まり、前の `build/` が残る | I4 |

## 受けいれ条件

- A1: `check = "ktav"` のある本を `golem build --target pdf --publication nope.json` でビルドすると、G03420 と終了コード 1 で終わり、`build/` はできない。

## テスト設計

- I1 から I5 は、`modules/golem-cli/test/CommandsSpec.hs` の偽の ktav のテストに、表の行ごとに足す（`root ADR 0778 I2, I3: …` など）。ktav に渡した引数の記録を計画の `fonts` と比べ、`build/` の全ファイルと `publication.lock.json` のバイト列を比べる。
- I3 は、`manifest.toml` が同じになるように、`--check-font-licenses` の有無だけを変えて比べる。`check = "ktav"` の行を足すと、フォントと原稿が同じでも PDF のバイト列が変わったためである。
- A1 も同じファイルに足す。手で確かめる項目は無い。

## トレードオフ

- `--publication` を読む処理を ktav で確かめるビルドの側に書き足すだけでも直る。しかし、`--source-map` と `--publication` を落とした二重の組み立てが残るので、一か所にまとめる。
- 二つの指定の組を拒む案は採らない。出版 CI の実行部は `golem build --publication` を呼ぶので（[run.sh:146](https://github.com/tett23/golem/blob/c2393f8905d617cc15f494fb10f4fed37f138549/scripts/publication/run.sh#L146)）、`check = "ktav"` の本を出版 CI で組めなくなるためである。
- 誤った `--publication` を付けたまま通っていたビルドは、G03420 から G03423 のどれかで止まる。指定のとおりに動くようになった結果なので、移行の期間は置かない。
- 出版プロファイルで選んだフォントに ktav の許可が無い本は、G08126 で止まるようになる。これまでは、使わないフォントを問い合わせて通っていた。
- ktav が拒んだビルドも `publication.lock.json` を残す。出版プロファイルのフォントを差し替えて組み直すには、このファイルを消して固定し直す必要がある。

## 参考文献

なし
