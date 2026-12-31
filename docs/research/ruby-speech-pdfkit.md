# PDFKit が読み上げに渡すルビ

調査した日は 2027-01-01、環境は macOS 27.0 である。
[root ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の受けいれ条件 A1 を確かめた。
VoiceOver は動かしていないので、音は確かめていない。

## 結果

『蟹工船』では、`ruby-speech = "base"` の PDF の要素に、読みは一つも現れなかった。
親文字は、814 個のルビのうち 813 個で一度ずつ現れた。
残る一つ、19 ページの「賄（まかない）」は、親文字も現れない。
したがって、A1 は「親文字が一度ずつ現れる」の部分を一か所で満たしていない。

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

「賄」の親文字が現れないのは、`"both"` の PDF と、この ADR を実装する前の版で組んだ PDF でも同じだった。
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

PDFKit は、親文字の範囲を後に続く読みの位置から求め、長さが 0 になった字を要素にしないとみられる。
これは結果からの推測で、PDFKit の実装は読んでいない。

読みを親文字の前か、ページの最後に置けば防げる。
ただし、どちらも PDFKit が抽出する文字列の順を変えるので、[ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の I4 と A3（抽出とコピーが変わらない）に反する。
この直しは、新しい ADR で決める。

## 確かめていないこと

- VoiceOver、Acrobat Reader、NVDA の音（[ADR 0888](../adr/0888-give-pdf-readers-ruby-bases-once.md) の A2 と A4）
- 横組みと、ほかの本で、親文字が現れないルビの割合

## 再現の手順

`samples/kanikosen` を写し、`[targets.pdf]` に `ruby-speech` を書かないものと `"both"` を書いたものを、`golem build --target pdf` で組む。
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
