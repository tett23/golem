# ADR 0757: golem_font における sofel_shape_plan_t のキャッシュと sofel_buffer_t の再利用

Status: accepted

## 文脈

[組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md) において、`samples/kanikosen`（約 128 ページ）のウォーム計測（n=3 中央値）では合計 `3.720s` のうち `pdf.embed` が `2.319s`（`62.3%`）を占めた。
`sample` プロファイル（n=8,475）では `sofel_read` が 959 件（`11.3%`）、`sofel_shape` が 878 件（`10.4%`）の合計 `21.7%` に達し、コールスタックは `sofel_shape::digest::add_ranges` および `sofel_read::layout::sanitize::assess` から `sofel_font::Font::shaping_tables -> sofel_shape::layout::Layout::new -> sofel_shape::plan::ShapePlan::new -> sofel_shape_plan_create -> golem_font_shape` であった。

同じオーバーヘッドは `samples/regex-engine`（`pdf.embed` `1.294s`、`22.7%`）、`samples/emet-book`（`1.292s`、`20.6%`）、および数学書 3 冊（`sofel_read` `10.1%` から `11.6%`、`sofel_shape` `5.4%` から `7.8%`）でも共通して観測されている。
この問題はピン版 `sofel`（`v1.0.0-rc4`、`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）を更新することなく、`modules/golem-font/cbits/golem/golem_font.c` 側で `sofel_shape_plan_t` と `sofel_buffer_t` を再利用することで解消できる。
本 ADR は、キャッシュキー、スレッド安全性、バッファプール、無効化条件、ならびに解放順序の契約を定める。

## 調査した事項

対象コミット `cef6d5e62` の Golem と、ピン版 `sofel`（`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）で次の事実を直接確認した。

- `modules/golem-font/cbits/golem/golem_font.c:21-44` の `struct golem_font` は `outline`、`outline_lock`、`metrics`、`location`、`font` を保持するが、シェイピング計画キャッシュとバッファプールは持たない。
- `modules/golem-font/cbits/golem/golem_font.c:659-708` の `golem_font_shape` は、呼び出しのたびに `sofel_language_create`（685 行）、`sofel_segment_guess`（690 行）、`sofel_shape_plan_create`（692 行）、`sofel_buffer_create`（693 行）、`sofel_shape`（696 行）、`sofel_buffer_destroy`（703 行）、`sofel_shape_plan_destroy`（704 行）、`sofel_language_destroy`（705 行）を実行している。
- `modules/golem-font/cbits/golem/golem_font.c:769-792` の `golem_font_set_coords` は `f->location` を破棄して作り直す。`modules/golem-font/cbits/golem/golem_font.h:102-104` はフォント使用前に呼ぶ契約としており、`modules/golem-font/src/Golem/Font.hs:288` が `loadFontAtWith` 内で呼び出す。
- ピン版 `sofel` の `crates/sofel-capi/include/sofel.h:3431-3434, 3676-3678` は、`sofel_shape_plan_t` をフォント、セグメント、およびフィーチャごとの不変オブジェクト（font が plan より長生きする必要がある）と定義し、`sofel_buffer_clear` がメモリを保持したまま Unicode モードへ戻すことを明記している。
- ピン版 `sofel` の `crates/sofel-shape/src/plan.rs:278-280` は、`ShapePlan` を不変かつスレッド間共有可能（"Immutable, and shareable between threads."）と文書化している。
- ピン版 `sofel` の `crates/sofel-capi/src/shape.rs:480-505` の `sofel_segment_guess` は `utf8`、`direction`、`script` から解決済みの `direction` と `script` を求め、`seg.language` はそのまま `out->language` へコピーするだけである。また `461-470` 行目の `resolved_from_c` は `Language` をクローンするため、計画作成後に一時的な `sofel_language_t*` を保持し続ける必要はない。
- ピン版 `sofel` の `crates/sofel-capi/src/shape.rs:518-565` の `sofel_shape_plan_create` は、呼び出しのたびに `ShapePlan::new(font.font.instance(location), props, &features)` を実行する。
- `modules/golem-font/src/Golem/Font.hs:141-142` の `c_shape` は `foreign import capi unsafe` として宣言されている。
- `modules/golem-font/test/ConcurrencySpec.hs:31-54` は、同一の `Font` に対する `shapeUnits` を複数 OS スレッドから並列に呼び出して単一スレッド結果との一致を検証している。

## 実装すること

`struct golem_font` に有界な `sofel_shape_plan_t` キャッシュ、有界な `sofel_buffer_t` フリーリスト、およびそれらを保護する専用のミューテックス `shape_lock` を追加し、`golem_font_shape` が計画とバッファを再利用する構成へ変更する。

1. `golem_font_open` で `shape_lock` を初期化し、`location_epoch` を `0` とする。
2. キャッシュキーは `sofel_segment_guess` による解決後の `(direction, script)`、言語文字列（`lang == NULL` または `""` の場合は空文字列として区別し、[root ADR 0585](0585-keep-shaping-language-independent-of-process-locale.md) の未指定意味論を維持する）、および `sofel_feature_parse` 後の `sofel_feature_t` 配列（要素数と順序を含む `(tag, value, start, end)` の完全一致）とする。
3. `shape_plan_cache` の上限は `SHAPE_PLAN_CACHE_CAP = 64`、参照カウントによる生存管理を行い、上限超過時は最も古く参照されたエントリ（LRU）を退避リストまたは即座破棄へ回す。
4. `sofel_shape_plan_create` と `sofel_shape` は `shape_lock` の外で実行し、ロック保持時間をキャッシュ検索、挿入、参照カウント増減、およびバッファの取り出しと返却だけに限定する。
5. キャッシュミスで `shape_lock` 外に作成した計画を挿入するときは、同一キーのエントリが別スレッドで先に登録されていれば重複作成した計画を破棄し、先行エントリを再利用する。あわせて `location_epoch` を確認し、作成中に `golem_font_set_coords` が走っていた場合はキャッシュへ登録せずに使い捨てで解放する。
6. キャッシュヒット時は `sofel_language_create` を呼ばず、保持している `sofel_shape_plan_t*` をそのまま `sofel_shape` へ渡す（`sofel_segment_guess` には `request.language = NULL` を渡して方向とスクリプトだけを解決する）。
7. 再利用バッファプール（上限 `SHAPE_BUFFER_POOL_CAP = 16`）を設け、取得直後に `sofel_buffer_clear` を実行し、失敗した場合は破損バッファを破棄して新規に `sofel_buffer_create` する。極端に大きな入力（`len > SHAPE_BUFFER_MAX_REUSE_BYTES = 65536`）に使ったバッファはプールへ戻さず破棄し、一時的な巨大段落によるメモリ常駐を防ぐ。
8. `golem_font_set_coords` が成功して `f->location` を差し替える際は、`shape_lock` を取得して `location_epoch` をインクリメントし、キャッシュ内の全エントリを破棄（`refcount > 0` の場合は `retired = 1` を立てて返却時に破棄）する。
9. `golem_font_close` は Haskell の `ForeignPtr` ファイナライザから他スレッドの `withForeignPtr` 使用終了後にのみ呼ばれる前提のもとで、キャッシュ内の全計画とプール内バッファを `sofel_location_destroy` および `sofel_font_destroy` より前に破棄し、その後 `pthread_mutex_destroy(&f->shape_lock)` を呼ぶ（`retired = 1` のエントリは最終参照者が `refcount == 0` になった時点で自己破棄する）。
10. `c_shape` の `foreign import capi unsafe` は維持する。ロック保持区間が極小のテーブル操作とポインタ付け替えに限られ、重い `sofel_shape_plan_create` と `sofel_shape` の間はロックを解放しているためである。

## 実装しないこと

- `tett23/sofel` リポジトリ側のコード変更およびピン版更新は行わない。
- 文字列単位やラン単位のシェイピング結果キャッシュは行わない（上位層 `Golem.Typeset.Memo` 等の責務とする）。
- `sofel_language_t` のプロセス共通キャッシュは行わない。
- `golem_font_shape` の外部 C シグネチャおよび Haskell の `shapeUnits` の公開シグネチャは変更しない。
- `docs/budgets.md` へのビルド時間予算の追加は行わない。

## 型とデータ構造

`modules/golem-font/cbits/golem/golem_font.c` 内に次の定数と構造体を追加し、`struct golem_font` を拡張する。

```c
enum {
  SHAPE_PLAN_CACHE_CAP = 64,
  SHAPE_BUFFER_POOL_CAP = 16,
  SHAPE_BUFFER_MAX_REUSE_BYTES = 65536
};

struct shape_plan_key {
  int32_t direction;
  uint32_t script;
  size_t lang_len;
  char *lang;
  size_t nfeatures;
  sofel_feature_t *features;
};

struct shape_plan_entry {
  struct shape_plan_key key;
  sofel_shape_plan_t *plan;
  uint64_t last_use;
  size_t refcount;
  uint8_t retired;
  struct shape_plan_entry *next;
};

/* struct golem_font への追加フィールド */
pthread_mutex_t shape_lock;
struct shape_plan_entry *shape_plans;
size_t shape_plan_count;
uint64_t shape_plan_clock;
uint64_t location_epoch;
sofel_buffer_t *shape_buffers[SHAPE_BUFFER_POOL_CAP];
size_t shape_buffer_count;
```

各 `shape_plan_entry` は `key.lang`（`lang_len == 0` なら `NULL`）と `key.features`（`nfeatures == 0` なら `NULL`）を所有し、エントリ破棄関数で `sofel_shape_plan_destroy(entry->plan)`、`free(entry->key.lang)`、`free(entry->key.features)`、`free(entry)` を順に解放する。
キャッシュ比較関数は `direction`、`script`、`lang_len`、`nfeatures` が一致した後に、`lang` と `features` を `memcmp` で比較する。
`features` は `sofel_feature_parse` 済みの配列を保持するため、空白や `+` などの表記差があっても同一の構造化フィーチャ列は同じキャッシュエントリへ収まる。

## 不変条件

- I1: 任意のフォント、位置座標、テキスト、スクリプト、言語、縦横方向、および OpenType フィーチャ列について、キャッシュ有効時の `shapeUnits` の戻り値（GID 列、クラスタ列、4 要素の位置配列）はキャッシュ無効時と全要素一致する。
- I2: 同一フォントに対する複数スレッドからの並列 `shapeUnits` 呼び出しにおいて、データ競合、解放済みメモリの参照、およびクラッシュが起きず、単一スレッド実行と同じ結果を返す。
- I3: アクティブなキャッシュ登録数は常に `SHAPE_PLAN_CACHE_CAP` 以下、プール内バッファ数は常に `SHAPE_BUFFER_POOL_CAP` 以下であり、`golem_font_close` はすべての計画とバッファを `sofel_location_destroy` および `sofel_font_destroy` より前に解放する。
- I4: `golem_font_set_coords` が成功して `f->location` が更新された後、更新前の `f->location` に紐づく計画は後続の `golem_font_shape` 呼び出しで再利用されない。
- I5: 言語未指定（`lang == NULL` または `""`）と明示的な言語指定はキャッシュキー上で区別され、`root ADR 0585` のロケール非依存性が保たれる。
- I6: `len < 0`、`max_glyphs < 0`、出力バッファ不足（`-(count + 1)` 戻り）、無効なフィーチャ列、`sofel_buffer_clear` 失敗、または `len > SHAPE_BUFFER_MAX_REUSE_BYTES` のいずれの境界でもメモリリークと破損バッファのプール混入を起こさない。

| 入力 | 期待 | 不変条件 |
| --- | --- | --- |
| 空文字列（`len == 0`）や `max_glyphs == 0` | 既存と同じ戻り値でバッファは安全に返却または破棄される | I1, I6 |
| `lang == NULL` と `lang == ""` と `lang == "ja"` | `NULL` と `""` は同じ未指定扱い、`"ja"` とは別エントリになる | I1, I5 |
| 65 種以上の異なる `(direction, script, lang, features)` の組 | アクティブ登録数が `64` を超えず、退避された計画も使用中なら破棄を遅らせる | I2, I3 |
| 17 スレッド以上からの同時 `shapeUnits` 呼び出し | 競合やクラッシュがなく、プール保持数は `16` 以下に収まる | I2, I3 |
| `len = 65536` と `len = 65537` | `65536` はプール返却、`65537` は `sofel_buffer_destroy` で破棄 | I3, I6 |
| 可変フォントで `golem_font_set_coords` 後に再シェイピング | 旧座標の計画は破棄され、新座標の結果が返る | I1, I4 |
| 出力バッファ不足（再試行パス） | 1 回目は `-(count + 1)` を返し、2 回目はキャッシュヒットして完全一致の結果を返す | I1, I6 |

## 受けいれ条件

- A1: `golem-font` の `golem-font-test`（`ConcurrencySpec` を含む）と `golem-font-race-test` がすべて通過し、`samples/kanikosen` の `--target pdf` 出力バイト列が変更前と一致する。
- A2: `samples/kanikosen` のウォーム計測（`golem build --target pdf --timings`、n=3 中央値）において、`sample` プロファイル上の `sofel_read` と `sofel_shape` の合計比率（ベースライン `21.7%`）が 50% 以上削減され、`pdf.embed`（ベースライン `2.319s`）が有意に短縮される。
- A3: `samples/regex-engine`、`samples/emet-book`、および数学書 3 冊の少なくとも代表 1 冊で、`pdf.embed` または `sofel_read` と `sofel_shape` の合計比率が悪化しないことを確認する。

## テスト設計

- `root ADR 0757 I1: cached shapeUnits matches uncached output`: 代表フォントで複数スクリプト、言語、縦横、フィーチャ（`palt`、`-liga`、`ssty=1` 等）の組み合わせを繰り返し呼び出し、結果が初回および変更前と一致することを検証する。
- `root ADR 0757 I2: concurrent shaping with plan cache and buffer pool`: `modules/golem-font/test/ConcurrencySpec.hs` の既存プロパティテストに加え、多様なフィーチャと方向を混在させてキャッシュ競合と退避を発生させながら並列実行し、単一スレッド結果との一致を検証する。
- `root ADR 0757 I3: plan cache eviction and buffer pool bounds`: C レベルテスト（または `golem-font-test` の補助 C テスト）で 65 種以上のキーを連続投入し、登録上限 `64` とプール上限 `16` が守られることおよび解放時の順序エラーやリークがないことを検証する。
- `root ADR 0757 I4: set_coords invalidates cached shape plans`: 可変フォントで座標設定前にシェイピングを行った後に `golem_font_set_coords` を呼び、再度シェイピングして新座標の結果と一致することを検証する。
- `root ADR 0757 I5: unspecified language stays distinct`: `lang == NULL`、`""`、および `"ja"` の組み合わせで結果の分離を検証する。
- `root ADR 0757 I6: buffer reuse boundaries and error paths`: `len = 0`、`len = 65536`、`len = 65537`、`max_glyphs` 不足、および不正フィーチャ文字列の境界ケースを検証する。
- `root ADR 0757 A2: kanikosen pdf.embed and sofel_read/shape profile`: 実装後にウォーム 3 回の中央値と `sample` を採取して比較結果を記録する（一回限りの確認であり `docs/budgets.md` には追加しない）。

## トレードオフ

フォントごとに最大 64 件の `sofel_shape_plan_t` と最大 16 本の `sofel_buffer_t` を保持するため、常駐メモリがフォント数に応じてわずかに増加する。
ただし、最大 65536 バイトを超えるテキストのバッファはプールへ戻さず破棄し、計画キャッシュも LRU で 64 件に制限するため、通常の書籍でメモリ増加は限定的である。
また、`shape_plan_cache` を線形探索で実装する理由は上限が 64 件と小さいためであり、ハッシュ表の複雑さを避けてバグとロック保持時間を抑える。
なお、`c_shape` を `safe` FFI へ変更すると短い 1 文字シェイピングごとの RTS 退避コストが増える可能性があるため、本 ADR では `unsafe` のままロック外で重い処理を実行する設計を選ぶ。

## 参考文献

- [組版ホットスポットの実測プロファイルとコード分析（2026-12-20）](../research/2026-12-20-typesetting-hotspot-analysis.md)
- [root ADR 0581](0581-use-sofel-for-shaping-and-font-processing.md)
- [root ADR 0585](0585-keep-shaping-language-independent-of-process-locale.md)
- [root ADR 0725](0725-avoid-cff-reparse-in-glyph-metrics.md)
- [golem-font ADR 0001](../golem-font/adr/0001-shaping-and-metrics.md)
- [`modules/golem-font/cbits/golem/golem_font.c`](../../modules/golem-font/cbits/golem/golem_font.c#L21-L792)
- [`modules/golem-font/cbits/golem/golem_font.h`](../../modules/golem-font/cbits/golem/golem_font.h#L63-L105)
- [`modules/golem-font/src/Golem/Font.hs`](../../modules/golem-font/src/Golem/Font.hs#L141-L395)
- [`modules/golem-font/test/ConcurrencySpec.hs`](../../modules/golem-font/test/ConcurrencySpec.hs#L31-L55)
- `sofel`（`fd98015e8fb2399c91abb00666a9c2ee04f02b70`）`crates/sofel-capi/include/sofel.h`、`crates/sofel-capi/src/shape.rs`、`crates/sofel-shape/src/plan.rs`
