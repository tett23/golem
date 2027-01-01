# PDFKit が読み上げに渡すルビ

調査した日は 2027-01-01、環境は macOS 27.0 である。
[root ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の受けいれ条件 A1 を確かめ、親文字が現れないルビを見つけた。
そのルビの読みを残すと決めた [root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) の受けいれ条件 A1 と A2 も、実装した後に確かめた。
この調査では VoiceOver を動かしていないので、音は確かめていない。

「読みを残した後の結果」の節のほかは、[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) を実装する前の版の結果である。

## 結果

『蟹工船』では、`ruby-speech = "base"` の PDF の要素に、読みは一つも現れなかった。
親文字は、814 個のルビのうち 813 個で一度ずつ現れた。
残る一つ、19 ページの「賄（まかない）」は、親文字も現れない。
したがって、この版は、[root ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の A1 の「親文字が一度ずつ現れる」の部分を一か所で満たしていなかった。

| 調べたこと | `"both"` | `"base"` |
| --- | --- | --- |
| ページ | 126 | 126 |
| 文字の要素（`AXStaticText`） | 5079 | 4265 |
| 親文字と読みが並ぶ要素の組 | 813 | 0 |
| 親文字の無いルビ | 1（読みの「まかない」だけが現れる） | 1（何も現れない） |

`"both"` の要素の文字列から、813 個の組の読みを除くと、「まかない」の四字のほかは `"base"` の要素の文字列と一致した（空白と改行は除いて比べた）。

`PDFPage` の `string` で抽出した文字列は、126 ページすべてで二つの PDF が一致した。
「蝸牛」「かたつむり」「船腹」「サイド」「函館」「はこだて」の検索も、同じページの同じ件数になった。

## 親文字が現れないルビ

「賄」の親文字が現れないのは、`"both"` の PDF と、[root ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) を実装する前の版で組んだ PDF でも同じだった。
どちらでも読みの「まかない」が現れるので、語は聞こえる。
`"base"` の PDF では、この語が読み上げから抜けるとみられる。

小さい原稿で、同じことを再現した。
縦組みの段落の終わりに、読みが四字で親文字が一字のルビを置くと、親文字が現れない。

| 原稿 | `"base"` の PDF の要素 |
| --- | --- |
| `飯だ[ruby のこぎり: 鋸]` | 「飯だ」 |
| `飯だ[ruby のこぎり: 鋸]は` | 「飯だ」「鋸」「は」 |
| `飯だ[ruby かたつむり: 蝸牛]` | 「飯だ」「蝸牛」 |

現れない「賄」と「鋸」では、PDFKit の選択範囲（`PDFSelection` の `bounds`）の、字の進む方向の長さが 0 だった。
内容のストリームの中で読みを置く所を変えると、結果が変わった。

| 一つめの原稿の PDF の書き換え | 「鋸」 |
| --- | --- |
| 書き換えない（親文字の直後に読み） | 現れない |
| 読みを親文字の前に置く | 現れる |
| 読みをページの内容の最後に置く | 現れる |
| 読みを消す | 現れる |

### 起きる条件

範囲の長さは、内容のストリームに書いた字の位置から、次のように計算した値と合った。

- 範囲の始まりは、親文字の一字目の始まりとする。同じ行の直前の字の終わりがそれより後ろにあれば、二つの中点とする。
- 範囲の終わりは、親文字の最後の字の終わりとする。読みの一字目の始まりがそれより前にあれば、二つの中点とする。
- 字の終わりは、位置に文字サイズを足したものとする。

縦組みでは、この差が 0 になると親文字が現れない。
差が負になる親文字は現れる。
この条件は結果からの推測で、PDFKit の実装は読んでいない。

読みの字数、親文字の字数、前後の字を変えたルビを 675 個並べた原稿で、計算と結果を比べた。

| 組み方向 | 計算で差が 0 | 現れなかった親文字 |
| --- | --- | --- |
| 縦組み | 20 | 20 |
| 横組み | 20 | 0 |

縦組みの 20 個は、ページごとの数も一致した。

### 本ごとの数

ルビのある本の PDF で、読みを消した PDF と要素を比べ、現れない親文字を数えた。

| 本 | 読みのあるルビ | 計算で差が 0 | 現れなかった親文字 |
| --- | --- | --- | --- |
| `kanikosen` | 814 | 1 | 1 |
| `pd-taira-no-masakado` | 1399 | 4 | 1（22 ページの「苟」） |
| `pd-koya-hijiri` | 2662 | 1 | 0 |
| `pd-ichiaku-no-suna` | 1327 | 0 | 0 |
| `pd-haru-to-shura` | 499 | 0 | 0 |
| `pd-ushiyama-hotel` | 177 | 0 | 0 |
| `manual` | 28 | 0 | 0 |

名前は `scripts/visual/build.sh` の入力の名前である。
計算は、現れなかった親文字をすべて含むが、現れた親文字も四つ含む。
`samples/law-philosophy`（読みのあるルビは 12 個）は、読みを消すと 29 ページの要素の割り当てがずれたので、数えられなかった。

### 読みが要素に残る場合

`complex-vertical` と `complex-vertical-multicol` の fixture では、アーティファクトにした読みが要素に混じる所があった。
`complex-vertical` では目次、`complex-vertical-multicol` では段をまたぐ段落で、一つの要素がほかの項目や見出しの字も含んでいた。
PDFKit がページの上の範囲をまとめて渡すためとみられるが、原因は調べていない。

### 防ぐ方法

読みを描く所を変えるか、抜けるルビだけ読みを `RT` の子に残せば、語は抜けない。
上の縦組みの 20 個で試した。

| 方法 | 現れるもの | 抽出した文字列 |
| --- | --- | --- |
| 読みを親文字の前に描く | 20 個とも親文字 | 43 ページのうち 6 ページで変わる |
| 読みを残す（`"both"` と同じ） | 20 個とも読みだけ | 43 ページすべてで同じ |

[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) は、抽出した文字列が変わらない、読みを残す方法を採った。
縦組みの行で、計算した差の絶対値が 0.01 ポイント以下のルビだけ、読みを `RT` の子に残す。

## 読みを残した後の結果

[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) を実装した版で `"base"` の PDF を組み、読みの字形をすべて取り除いた PDF と要素を比べた。
取り除くと現れる親文字を、現れない親文字として数えた。

| PDF | ルビ | 読みを残したルビ | 現れない親文字 | 親文字も読みも現れないルビ |
| --- | --- | --- | --- | --- |
| `kanikosen` | 814 | 1（19 ページ） | 1 | 0 |
| `pd-taira-no-masakado` | 1399 | 4（6、9、22、49 ページ） | 1 | 0 |
| 675 個のルビの縦組みの原稿 | 675 | 20 | 20 | 0 |

`kanikosen` と `pd-taira-no-masakado` では、どのルビも親文字か読みの少なくとも一方が現れたので、[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) の A1 を満たす。
675 個の原稿では、現れない 20 個の親文字の所に、どれも読みが現れたので、A2 を満たす。

`pd-taira-no-masakado` の残りの三つ、6 ページの「抑（そも〳〵）」、9 ページの「苟（いやしく）」、49 ページの「恣（ほしいまゝ）」では、親文字と読みの両方が現れた。
この三つは、プレビュー.app では二回読まれるとみられる。

直前の字が欧文や数字のルビも、縦組みの 405 個で調べた。
読みは 1 字から 9 字、親文字は「志」「身体」「蟹工船」、直前は `A`、`だi`、`だHAT`、`Was`、`だ12` である。
読みを残したルビは 15 個で、現れない親文字 12 個をすべて含んでいた。
余分に残した三つは、どれも直前が `A` だけのルビである。

## 確かめていないこと

- VoiceOver で「まかない」が一度読まれること（[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) の A3）。VoiceOver での『蟹工船』の聞き取り（[root ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の A2）は、[root ADR 0891](../adr/0891-keep-readings-where-pdfkit-drops-the-ruby-base.md) の前の PDF で行った（[聞き取りの記録](../audits/2027-01-01-adr0888-voiceover-check.md)）。
- Acrobat Reader と NVDA の音（[ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の A4）
- 文字サイズの違う字の直後のルビと、`other=` のあるルビで、計算と結果が合うこと
- Acrobat Reader での検索とコピー（[ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の A4）

## 再現の手順

`samples/kanikosen` か、`pd-taira-no-masakado` の元の `examples/driver/pd/taira-no-masakado` を写し、`[targets.pdf]` に `ruby-speech` を書かないものと `"both"` を書いたものを、`golem build --target pdf` で組む。
次のプログラムを `swiftc` でコンパイルし、PDF のパスを渡すと、`PDFView` が公開する要素を全ページぶん書き出す。

```swift
import AppKit
import PDFKit
let doc = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let view = PDFView(frame: NSRect(x: 0, y: 0, width: 800, height: 1000))
view.document = doc
let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
window.contentView = view
view.layoutDocumentView()
RunLoop.current.run(until: Date(timeIntervalSinceNow: 1))
func dump(_ element: Any, _ depth: Int) {
  if depth > 20 { return }
  let e = element as? NSAccessibilityProtocol
  let value = e?.accessibilityValue().map { "\($0)" } ?? "-"
  print(String(repeating: "  ", count: depth), e?.accessibilityRole()?.rawValue ?? "-", value)
  for child in e?.accessibilityChildren() ?? [] { dump(child, depth + 1) }
}
dump(view, 0)
```
