# Markdown と Mermaid の移行見本

この原稿は、既存の Markdown ファイルから Golem へ移行する手順を示す見本である。変換後も元の `manuscript.md` は削除も変更もされず、そのまま手元に残る。

## 基本的な記法

Golem の変換コマンドは、**太字**や*斜体*といったインラインの装飾や、箇条書きを `.gm` の記法へ写す。

- 見出しは `#` の階層を保ったまま変換される。
- **強調**と*斜体*はそれぞれ `[strong: ...]` と `[italic: ...]` になる。
- 箇条書きの項目はそのままの順序で出力される。

## 数式と図の表現

インライン数式 $E = mc^2$ や、次のような別行立て数式も `--dialect zenn` を指定して変換できる。

$$
\sum_{i=1}^{n} i = \frac{n(n+1)}{2}
$$

Mermaid のコードブロックは、変換後もコードブロックとしてそのまま保持される。

```mermaid
flowchart LR
  MD["manuscript.md"] --> IMP["golem import"]
  IMP --> GM["chapters/01.gm"]
  GM --> PDF["golem build"]
```
