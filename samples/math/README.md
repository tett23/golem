# 数式組版の教科書と試験原稿

数式と TikZ の PoC で組んだ原稿と、そのときの PDF を収録する。
原稿は数式の行分割、採番、相互参照と可換図式を検査するために使う。

| 原稿 | PDF |
| --- | --- |
| [論理、集合と写像](logic/manifest.toml) | [組版見本](logic/preview.pdf) |
| [圏論入門](category/manifest.toml) | [組版見本](category/preview.pdf) |
| [楕円曲線関数入門](elliptic/manifest.toml) | [組版見本](elliptic/preview.pdf) |
| [群と束](groups-lattices/manifest.toml) | [組版見本](groups-lattices/preview.pdf) |
| [ベイズ統計入門](stats/manifest.toml) | [組版見本](stats/preview.pdf) |
| [ペアノ数から型システムへ](types/manifest.toml) | [組版見本](types/preview.pdf) |
| [unicode-math の試験](unicode-math/manifest.toml) | [組版見本](unicode-math/preview.pdf) |

原稿を再ビルドするには、`sh samples/math/prepare-fonts.sh` で各プロジェクトにフォントを置く。
PoC の Golem バイナリで、各プロジェクトのディレクトリから `golem build --target pdf` を実行する。
`main` の Golem に数式と TikZ の本実装が入るまでは、同梱の PDF で組版結果を確認できる。
