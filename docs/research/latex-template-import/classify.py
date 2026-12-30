import re,sys,os,glob,collections,json
R=sys.argv[1]; V='-v' in sys.argv
# template -> (style files (own), manuscript tex files)
T={
'京都大 情報学 kuisthesis':('SoftwareFoundationGroupAtKyotoU_kuisthesis-template',['kuisthesis.sty','kuisthesis.cls'],['guide.tex','eguide.tex']),
'東京大 CS iscs-thesis-r':('shiatsumat_iscs-thesis',['iscs-thesis-r.cls'],['sample-masters.tex','sample-senior.tex']),
'東京大 人間環境学 (非公式)':('maki8maki_MThesisTemplate',['classes/*.cls','classes/style/*.sty'],['main.tex','summary.tex','sections/*.tex']),
'NAIST 情報':('chez-shanpu_NAIST-master-thesis-template',['*.sty'],['main.tex','sections/*.tex','tables/*.tex']),
'筑波大 図書館情報':('tan1p0p_slis-master-en',['*.sty'],['main.tex']),
'慶應大 理工 (研究室)':('kaityo256_master_thesis',['master_thesis.sty'],['thesis.tex']),
'名古屋大 ISEE (研究室)':('akira-okumura_MasterThesisTemplate',['thesis_cover.sty','preamble.tex'],['main.tex','[A-Z]*.tex']),
'東京理科大 機械 (研究室)':('tsukahara-lab_TUS-ME_thesis_template',['settings.sty','abstract/*.sty'],['main.tex','abstract/*.tex','chapter/*.tex']),
'愛媛大 NLP (研究室)':('EhimeNLP_enlp-thesis-template',['src/enlp.cls','src/enlp-logo.sty','src/enlp-bibtex.sty'],['sample/sample.tex','docs/documentation.tex']),
'宮崎大 (研究室)':('KatLab-MiyazakiUniv_katlab-master-thesis-template',['languages.sty','packages/miyazaki-u-paper.sty','packages/grad-abst.sty','packages/jtwocolumn.sty'],['paper.tex','outline.tex','chapters/*.tex']),
'北九州市立大 (非公式)':('44103_ujthesis-uk_template',['ujthesis-uk.cls'],['*.tex']),
'mknthesis (大学校)':('KusaReMKN_mknthesis',['mknthesis.sty'],[]),
'同志社大 文化情報 (卒論)':('dfukagaw28_bunjo-sotsuron',['cisbmdstyle.sty','jcis.sty'],['main.tex','sample*.tex']),
'香川高専 情報 (卒論)':('somando_nitkc-graduation-latex-template',['package.sty','settings.tex'],['main.tex','contents.tex','details.tex','acknowledgment.tex','appendix.tex','references.tex']),
}
def strip(s):
    out=[]
    for l in s.replace('\r\n','\n').replace('\r','\n').split('\n'):
        l=re.sub(r'(?<!\\)((?:\\\\)*)%.*',r'\1',l)
        if l.strip(): out.append(l)
    return out
def units(lines):
    u=[];d=0
    for l in lines:
        u.append(l); t=re.sub(r'\\[{}\\]','',l)
        d+=t.count('{')-t.count('}')
        if d<=0: yield u; u=[]; d=0
    if u: yield u
RULES=[
('表紙と書誌', r'maketitle|titlepage|cover|kyokucho|advisor|supervis|studentn|student|@?(title|author|date|etitle|eauthor|dept|department|univ|major|faculty|degree|academic|submit|keyword|affil|belong|nendo|year|abstract|jtitle|laborator|committee|profes|teacher|chair|gradu|course|school|grade|thesis|type)|acknowledg|approval|signature|概要|要旨|指導|年度|学籍|専攻|修士|卒業|論文'),
('参考文献', r'bibl|cite|bibitem|newblock|\bnatb'),
('柱とノンブル', r'\\ps@|pagestyle|evenhead|oddhead|oddfoot|evenfoot|markboth|markright|sectionmark|chaptermark|headrule|fancyh|fancyf|lhead|rhead|chead|cfoot|pagenumbering|thispagestyle'),
('目次', r'tableofcontents|listof|\\l@|contentsline|starttoc|tocline|toc|@dotted|@pnum|@tocrmarg|numberline'),
('見出し', r'startsection|\\(sub)*section|\\chapter|makechapterhead|makeschapterhead|@chap|@schap|@part|\\part\b|\\paragraph|\\subparagraph|\\secdef|titleformat|titlespac|appendix|prechaptername|postchapter|@secnt|headfont|\\the(sub)*section|\\thechapter|secnumdepth|@sect|@seccnt|@afterheading|frontmatter|mainmatter|backmatter'),
('図表と定理と注', r'caption|figure|table|float|fps@|ftype@|\\ext@|fnum@|topfrac|bottomfrac|textfrac|topnumber|totalnumber|bottomnumber|dbltop|footnot|fnsym|@makefn|theorem|equation|arraycol|tabcol|arrayrule|doublerule|fbox|abovedisplay|belowdisplay|@fp|lstset|listing|\\eqn|proof|colorbox|subfig|displaym'),
('リスト', r'itemi|enumi|enum|labelitem|leftmargin|labelsep|labelwidth|topsep|partopsep|itemsep|listpar|@list|description|verse|quot|itemize|trivlist'),
('版面', r'textwidth|textheight|sidemargin|topmargin|headheight|headsep|footskip|geometry|paperwidth|paperheight|marginpar|columnsep|columnseprule|topskip|twocolumn|onecolumn|oneside|twoside|landscape|hoffset|voffset|papersize|a4paper|b5paper|mag\b|pdfpage|column|maxdepth|\\setpage|footins'),
('書体と文字組みと行送り', r'baselinestretch|baselineskip|lineskip|normalsize|\\(tiny|script|footnotesize|small|large|Large|LARGE|huge|Huge)|setsize|fontsize|font|\\(rm|bf|it|sf|tt|sc|sl|mc|gt|cal)\b|parindent|parskip|kanji|xkanji|penalty|jfont|tfont|\\sloppy|emergencystretch|mathversion|ptsize|zw|jspaceskip|hbadness|linespread|DeclareText|Cht|Cwd|stretch|interline|rensuji|english|kinsoku'),
('既存パッケージの読み込みと設定', r'RequirePackage|usepackage|PassOptions|LoadClass|hypersetup|input|graphicspath|sisetup|DeclareGraphics|crefname|definecolor|pgfplot|usetikz|hyphenation'),
('クラスの枠組み', r'ProvidesClass|ProvidesPackage|NeedsTeX|DeclareOption|ProcessOptions|ExecuteOptions|endinput|makeatletter|makeatother|typeout|ClassWarning|PackageWarning|AtBeginDocument|AtEndOf|\\newif|\\if|\\else|\\fi|ClassError|ClassInfo|CurrentOption|option'),
]
CR=[(n,re.compile(p)) for n,p in RULES]
DEF=re.compile(r'\\(?:(?:re)?newcommand|providecommand|DeclareRobustCommand|DeclareMathOperator|NewDocumentCommand|DeclareDocumentCommand)\*?\s*\{?\s*(\\[A-Za-z@]+)|\\(?:[gex]?def|let)\s*(\\[A-Za-z@]+)|\\(?:re)?newenvironment\*?\s*\{([^}]*)\}|\\newtheorem\*?\{([^}]*)\}|\\newcommand\s*\{?\\([A-Za-z@]+)')
def exp(d,ps):
    r=[]
    for p in ps:
        for f in sorted(glob.glob(os.path.join(R,d,p))):
            if f not in r: r.append(f)
    return r
tot=collections.Counter(); 
for name,(d,sf,tf) in T.items():
    c=collections.Counter(); defs={}; un=[]
    prog=collections.Counter(); n=0
    for f in exp(d,sf):
        L=strip(open(f,encoding='utf-8',errors='replace').read()); n+=len(L)
        for u in units(L):
            s='\n'.join(u); m=DEF.search(u[0]); head=None
            if m:
                g=[x for x in m.groups() if x]; head=g[0] if g else None
                if head: defs.setdefault(head,os.path.basename(f))
            cat=None
            if head:
                for k,r in CR:
                    if r.search(head): cat=k;break
            if not cat:
                for k,r in CR:
                    if r.search(s): cat=k;break
            if not cat: cat='未分類'; un.append(s[:90].replace('\n','⏎'))
            c[cat]+=len(u)
        s='\n'.join(L)
        for k,p in {'\\if系':r'\\if[a-zA-Z@]*|\\@if[a-z]+','\\expandafter':r'\\expandafter','\\csname':r'\\csname|\\@name(use|def)','\\catcode':r'\\catcode','\\futurelet等':r'\\futurelet|\\@ifnextchar|\\@ifstar','\\special':r'\\special','expl3':r'\\ExplSyntaxOn','\\directlua':r'\\directlua','\\loop等':r'\\loop|\\@tfor|\\@for|\\@whil'}.items():
            prog[k]+=len(re.findall(p,s))
    tex='\n'.join('\n'.join(strip(open(f,encoding='utf-8',errors='replace').read())) for f in exp(d,tf) )
    pk=re.findall(r'\\(?:usepackage|RequirePackage)\s*(?:\[[^\]]*\])?\s*\{([^}]*)\}', tex+'\n'.join('\n'.join(strip(open(f,encoding='utf-8',errors='replace').read())) for f in exp(d,sf)))
    pk=sorted({x.strip() for p in pk for x in p.split(',') if x.strip()})
    dc=re.findall(r'\\documentclass\s*(\[[^\]]*\])?\s*\{([^}]*)\}',tex)
    used={}
    for h in defs:
        if h.startswith('\\') and '@' not in h:
            k=len(re.findall(re.escape(h)+r'(?![A-Za-z@])',tex))
        elif not h.startswith('\\'): k=len(re.findall(r'\\begin\{'+re.escape(h)+r'\}',tex))
        else: k=0
        if k: used[h]=k
    print('=====',name,'行',n,'定義',len(defs)); print('  ',dict(c.most_common())); print('   prog',{k:v for k,v in prog.items() if v}); print('   dc',dc[:4]); print('   pk',len(pk),' '.join(pk)); print('   used',len(used),used)
    if V: print('   未分類:',un[:25])
    tot+=c
print(sum(tot.values()),[(k,v,round(100*v/sum(tot.values()),1)) for k,v in tot.most_common()])
