"""gen.py DIR: the manuscripts of the trial, all made here (root ADR 0883)."""
import os, sys
D = sys.argv[1]
os.makedirs(D, exist_ok=True)
def w(n, s): open(os.path.join(D, n + '.tex'), 'w', encoding='utf-8', newline='\n').write(s)
def copied(body, k): return '\\documentclass{article}\n\\newcommand{\\bb}{' + body + '}\n\\begin{document}\n' + '\\bb ' * k + '\n\\end{document}\n'
bodies = {'q': '\\q' * 4500, 'pct': '\\%' * 4500, 'emph': '\\emph{a}' * 1125, 'math': '$x$' * 3000, 'foot': '\\footnote{甲}\\begin{itemize}\\item 乙\\end{itemize}' * 160}
for name, body in bodies.items():
    for k in (29, 60): w('%s%d' % (name, k), copied(body, k))
unit = '\\footnote{甲}\\begin{itemize}\\item 乙\\end{itemize}' * 6
def tower(d):
    names = ['z' + chr(97 + i) * 2 for i in range(d + 1)]
    s = '\\documentclass{article}\n\\newcommand{\\%s}{%s}\n' % (names[d], unit)
    for i in range(d - 1, -1, -1): s += '\\newcommand{\\%s}{\\%s\\%s}\n' % (names[i], names[i + 1], names[i + 1])
    return s + '\\begin{document}\n\\%s\n\\end{document}\n' % names[0]
w('tower14', tower(14))
w('q1m', '\\begin{document}\n' + '\\q' * (512 * 1024) + '\n\\end{document}\n')
para = '吾輩は猫である。名前はまだ無い。どこで生れたかとんと見当がつかぬ。' * 10
def thesis(n):
    s = '\\documentclass{article}\n\\newcommand{\\kw}[1]{\\textbf{#1}}\n\\begin{document}\n'
    for i in range(n):
        if i % 30 == 0: s += '\\section{節%d}\\label{sec:%d}\n' % (i, i)
        s += para + '\\kw{語}と\\kw{句}は$x_%d$である\\footnote{注%d}。\\cite{a%d}\n\n' % (i, i, i)
    return s + '\\end{document}\n'
w('thesis', thesis(900))
w('thesis4', thesis(3600))
# files beside the manuscript, one of them not there
w('parts', '\\documentclass{article}\n\\begin{document}\n\\input{part1}\\input{part2}\\input{none}\\input{../out}\n\\end{document}\n')
w('part1', '\\section{甲}本文\\input{part2}\n')
w('part2', '乙$a$\\footnote{丙}\n')
w('empty', '')
