# Golem の組版見本

[driver の見本](driver/README.md) には、本文の縦組みと横組み、図版、ドロップキャップ、Emet の関数などを含むプロジェクトがある。
各見本を Aleph で開くには、`manifest.toml` があるディレクトリを選ぶ。
リポジトリのルートで `sh examples/prepare.sh` を実行すると、見本に必要なフォントとプラグインがそろう。
見本の案内に、各プロジェクトで指定する出力形式を記す。

[Emet のジェネラティブアート](../samples/emet-generative-art/README.md) は、Emet が返すレイアウト IR の図版を、Golem が 100 点の作品として A4 の冊子に組む見本である。
冊子をビルドすると、幾何学模様や極細線、線形と放射状のグラデーションを使った作品を確認できる。

外部原稿からの移行を試す見本として、[Markdown + Mermaid マイグレーション](migration-markdown-mermaid/README.md) と [LaTeX + TikZ マイグレーション](migration-latex-tikz/README.md) がある。
どちらも元の原稿（`manuscript.md` / `manuscript.tex`）を削除や変更せずに `chapters/01.gm` を生成し、数式や図を含む PDF 等を組版できる。
