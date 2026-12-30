"""Write the 19 hand-written LaTeX examples of the research note into the current directory.

N.tex has the definitions and the text; N.body.tex has only the text.
"""
C={
'01-cover':(r'''\makeatletter
\def\studentnumber#1{\gdef\@studentnumber{#1}}
\renewcommand{\maketitle}{\begin{titlepage}\begin{center}{\LARGE \@title}\par\vspace{2cm}\begin{tabular}{ll}学籍番号 & \@studentnumber\\氏名 & \@author\end{tabular}\end{center}\end{titlepage}}
\makeatother
\title{題名}\author{山田太郎}\studentnumber{A123}''',r'''\maketitle
本文です。'''),
'02-startsection':(r'''\makeatletter
\renewcommand{\section}{\@startsection{section}{1}{\z@}{1.5\baselineskip}{.5\baselineskip}{\normalfont\large\bfseries}}
\makeatother''',r'''\section{方法}
本文です。'''),
'03-chapterhead':(r'''\makeatletter
\def\@makechapterhead#1{\vspace*{2cm}{\Huge 第\thechapter 章\quad #1\par}\vspace{1cm}}
\makeatother''',r'''\chapter{序論}
本文です。'''),
'04-thefigure':(r'''\renewcommand{\thefigure}{\thesection.\arabic{figure}}''',r'''\section{方法}
\begin{figure}[tb]
\centering
\caption{装置の図}\label{fig:a}
\end{figure}
図\ref{fig:a}を見る。'''),
'05-newtheorem':(r'''\newtheorem{theorem}{定理}[section]
\newtheorem{lemma}[theorem]{補題}''',r'''\section{方法}
\begin{lemma}[小さい補題]\label{lem:a}
主張です。
\end{lemma}
補題\ref{lem:a}より従う。'''),
'06-makecaption':(r'''\makeatletter
\long\def\@makecaption#1#2{\vskip 5pt \setbox0=\hbox{#1：#2}\ifdim\wd0>\hsize #1：#2\par\else\hbox to\hsize{\hfil\box0\hfil}\fi}
\makeatother''',r'''\begin{table}
\caption{測定の結果}
\begin{tabular}{lr}
甲 & 1\\
乙 & 2
\end{tabular}
\end{table}'''),
'07-captype':(r'''\makeatletter
\newcommand{\figcaption}[1]{\def\@captype{figure}\caption{#1}}
\newcommand{\tblcaption}[1]{\def\@captype{table}\caption{#1}}
\makeatother''',r'''\begin{figure}
\begin{minipage}{.5\linewidth}
左の中身\figcaption{左の図}
\end{minipage}
\begin{minipage}{.5\linewidth}
右の中身\tblcaption{右の表}
\end{minipage}
\end{figure}'''),
'08-figcommand':(r'''\newcommand{\fig}[4]{\begin{figure}[tb]\centering\includegraphics[width=#2]{#1}\caption{#3}\label{#4}\end{figure}}''',r'''前の文です。

\fig{a.pdf}{8cm}{装置の図}{fig:a}

図\ref{fig:a}を見る。'''),
'09-ifnextchar':(r'''\makeatletter
\def\memo{\@ifnextchar[{\@memo}{\@memo[注]}}
\def\@memo[#1]#2{【#1】#2}
\makeatother''',r'''前の文。\memo{確認する。}\memo[重要]{直す。}後の文。'''),
'10-delimited':(r'''\def\ymd#1/#2/#3;{#1年#2月#3日}''',r'''提出は\ymd 2027/1/31;です。'''),
'11-loop':(r'''\makeatletter
\newcommand{\members}[1]{\@for\m:=#1\do{\m さん、}}
\makeatother''',r'''参加者は\members{山田,田中,鈴木}以上です。'''),
'12-csname':(r'''\newcommand{\defterm}[2]{\expandafter\def\csname term@#1\endcsname{#2}}
\newcommand{\term}[1]{\csname term@#1\endcsname}
\defterm{ml}{機械学習}''',r'''これは\term{ml}の論文です。'''),
'13-japanese-name':(r'''\newcommand{\図}[1]{図\ref{#1}}
\def\研究室#1{\gdef\labname{#1}}''',r'''\研究室{佐藤研究室}\図{fig:a}を見る。'''),
'14-ruby':(r'''\newcommand{\ruby}[2]{\leavevmode\vbox{\offinterlineskip\halign{\hfil##\hfil\cr\tiny #2\cr #1\cr}}}''',r'''これは\ruby{漢字}{かんじ}です。'''),
'15-tcolorbox':(r'''\usepackage{tcolorbox}
\newtcolorbox{point}[1]{colback=white,title=#1}''',r'''\begin{point}{要点}
大事なことです。
\end{point}'''),
'16-optional-default':(r'''\newcommand{\unit}[2][kg]{#2\,#1}''',r'''重さは\unit{10}で、長さは\unit[m]{3}です。'''),
'17-newenvironment':(r'''\newenvironment{condition}{\begin{quote}\textbf{条件}\ }{\end{quote}}''',r'''\begin{condition}
温度は20度です。
\end{condition}'''),
'18-hbox':(r'''\newcommand{\kintou}[2]{\hbox to #1{\kanjiskip=0pt plus 1fil #2}}''',r'''氏名：\kintou{5zw}{山田}です。'''),
'19-ifx':(r'''\makeatletter
\def\@subtitle{}
\newcommand{\subtitle}[1]{\def\@subtitle{#1}}
\newcommand{\showsubtitle}{\ifx\@subtitle\empty 副題なし\else 副題：\@subtitle\fi}
\makeatother''',r'''\subtitle{実験の報告}\showsubtitle 。'''),
}
for k,(p,b) in C.items():
    open(k+'.tex','w').write('\\documentclass{jsreport}\n'+p+'\n\\begin{document}\n'+b+'\n\\end{document}\n')
    open(k+'.body.tex','w').write(b+'\n')
