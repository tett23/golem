"""Count how many templates and macro files use each way of writing macros.

usage: python3 -I patterns.py TEMPLATES MACROS

TEMPLATES holds the 14 clones that classify.py reads; only the style files
that classify.py lists as the template's own are read. MACROS is a flat
directory of the files listed in macro-sources.tsv.
Nothing is run in TeX. Comments are cut and the text is matched with regular
expressions, so the numbers are estimates.
"""
import ast
import glob
import os
import re
import sys

PATTERNS = [
    ('表紙を \\maketitle ごと作り直す',r'\\(?:(?:re)?newcommand\*?\{?|def)\s*\\@?maketitle\b'),
    ('値を \\def\\@名前 にためる',r'\\(?:g|long\\)?def\s*\\[^\W\d_]+\s*#1\s*\{\s*\\(?:g|x|e)?def\s*\\@[A-Za-z@]+\s*\{#1\}|\\newcommand\*?\{?\\[^\W\d_]+\}?\[1\]\s*\{\s*\\(?:g|x|e)?def\s*\\@?[A-Za-z@]+\s*\{#1\}'),
    ('見出しを \\@startsection で定義する',r'\\@startsection'),
    ('章見出しの \\@makechapterhead か \\@chapter を定義する',r'(?:\\def|\\renewcommand\*?\{?)\s*\\@(?:makes?chapterhead|s?chapter)\b'),
    ('番号の形 \\the… を定義し直す',r'(?:\\def|\\renewcommand\*?\{?)\s*\\the[a-z]+'),
    ('番号を親でリセットする (\\@addtoreset, \\numberwithin)',r'\\@addtoreset|\\numberwithin|\\counterwithin'),
    ('\\newtheorem で定理環境を作る',r'\\newtheorem|\\declaretheorem|\\newtcbtheorem'),
    ('キャプションの \\@makecaption を定義し直す',r'\\@makecaption'),
    ('\\@captype で図表の外にキャプションを置く',r'\\def\s*\\@captype'),
    ('図や表をまとめて入れる独自命令',r'(?s)\\(?:newcommand\*?\{?|def)\s*\\[^\W\d_]+\}?(?:\[\d\]|(?:#\d)+)[^\n]*\n?.{0,300}?\\begin\{(?:figure|table)\*?\}'),
    ('目次の行 \\l@… や \\@dottedtocline を定義する',r'\\def\s*\\l@|\\renewcommand\*?\{?\s*\\l@|\\@dottedtocline'),
    ('文献の体裁 (\\@biblabel, thebibliography) を定義し直す',r'\\def\s*\\@biblabel|\\renewcommand\*?\{?\\@biblabel|newenvironment\*?\{thebibliography\}|\\def\\thebibliography'),
    ('柱とノンブルの \\ps@… を定義する',r'\\def\s*\\ps@'),
    ('\\@ifnextchar か \\@ifstar で引数を見て分ける',r'\\@ifnextchar|\\@ifstar|\\futurelet|\\@testopt|\\@dblarg'),
    ('\\ifx で空かどうかなどを見て分ける',r'\\ifx\b'),
    ('\\newif で切り替えを作る',r'\\newif\b'),
    ('区切りつきの引数 (\\def\\x#1,#2.)',r'\\(?:long\\)?[gex]?def\s*\\(?:[^\W\d_]|@)+(?![^\W\d_]|@)(?=[^{}\n\\]*#)(?!\s*(?:#+\d\s*)+\{)[^{}\n]*\{'),
    ('\\expandafter を使う',r'\\expandafter'),
    ('\\csname で名前を組み立てる',r'\\csname|\\@nameuse|\\@namedef'),
    ('繰り返し (\\@for, \\@tfor, \\loop, \\foreach)',r'\\@t?for\b|\\loop\b|\\foreach|\\@whilenum'),
    ('箱を直接組む (\\hbox, \\vbox, \\setbox, \\halign)',r'\\hbox|\\vbox|\\setbox|\\halign'),
    ('長さを計算する (\\advance, \\addtolength, \\dimexpr)',r'\\advance|\\addtolength|\\dimexpr'),
    ('日本語の名前の命令',r'\\(?:def|newcommand\*?\{?|let)\s*\\[぀-ヿ㐀-鿿]'),
    ('ルビ',r'\\(?:def|newcommand\*?\{?)\s*\\(?:ruby|kana|furi|rubi)|\{(?:pxrubrica|okumacro|luatexja-ruby)\}'),
    ('TikZ か tcolorbox',r'\\tikz|tikzpicture|tcolorbox|\\tcb'),
    ('\\catcode を変える',r'\\catcode'),
    ('\\special を使う',r'\\special\b'),
    ('Lua を使う',r'\\directlua|\{luacode'),
    ('expl3 を使う',r'\\ExplSyntaxOn'),
    ('出力の手順に割り込む (\\output, \\everypar, \\AtBeginShipout)',r'\\output\b|\\everypar|\\AtBeginShipout|\\shipout'),
]


def decode(data):
    for encoding in ('utf-8', 'cp932', 'euc_jp', 'iso2022_jp'):
        try:
            return data.decode(encoding)
        except UnicodeDecodeError:
            pass
    return data.decode('latin-1')


def read(path):
    with open(path, 'rb') as f:
        return re.sub(r'(?<!\\)%.*', '', decode(f.read()))


def template_table():
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, 'classify.py'), encoding='utf-8') as f:
        for node in ast.parse(f.read()).body:
            if isinstance(node, ast.Assign) and getattr(node.targets[0], 'id', '') == 'T':
                return ast.literal_eval(node.value)
    raise SystemExit('classify.py has no table T')


def main():
    templates, macros = sys.argv[1:3]
    own = []
    for repo, styles, _ in template_table().values():
        files = [f for s in styles for f in sorted(glob.glob(os.path.join(templates, repo, s)))]
        own.append('\n'.join(read(f) for f in files))
    found = [read(os.path.join(macros, f)) for f in sorted(os.listdir(macros))]
    print(f'| 書き方 | 雛形 {len(own)} 件 | 集めたファイル {len(found)} 個 |')
    print('| --- | --- | --- |')
    for name, pattern in PATTERNS:
        counts = [sum(1 for s in group if re.search(pattern, s)) for group in (own, found)]
        print(f'| {name} | {counts[0]} | {counts[1]} |')


main()
