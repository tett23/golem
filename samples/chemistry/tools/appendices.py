"""Write the appendices that come from the data files.

usage: python3 tools/appendices.py   (in the directory of the book)
"""
import math, re, sys
sys.argv = ["figures"]
exec(open("tools/figures.py", encoding="utf-8").read().split("MACROS = {")[0])

SUP = str.maketrans("0123456789+-", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻")
JA = {r[1]: r[2] for r in elements()}
SYM = {int(r[0]): r[1] for r in elements()}

def opener(title, label, lead):
    return "@master opener\n@label %s\n@nonumber\n# %s\n\n@style lead\n%s\n\n@page-break\n@master body\n\n" % (label, title, lead)

def config(s):
    s = re.sub(r"\([^)]*\)", "", s).strip()
    core, shells = re.match(r"(\[\w+\])?\s*(.*)", s).groups()
    s = (core or "") + " ".join(sorted(shells.split(), key=lambda t: (int(t[0]), "spdf".index(t[1]))))
    s = re.sub(r"\[(\w+)\]\s*", r"\\[\1\\] ", s)
    return re.sub(r"(\d[spdf])(\d+)", lambda m: m[1] + m[2].translate(SUP), s)

def duration(s):
    if s == math.inf: return "見えていない"
    def n(v): return ("%.2g" % v) if v < 100 else str(int(float("%.2g" % v)))
    y = s/YEAR
    if y >= 1e12:
        e = int(math.floor(math.log10(y))); return "[math: %.1f \\times 10^{%d}] 年" % (y/10**e, e)
    for u, k in ((1e8, "億年"), (1e4, "万年"), (1, "年")):
        if y >= u: return "%s %s" % (n(y/u), k)
    for u, k in ((86400, "日"), (3600, "時間"), (60, "分"), (1, "秒"), (1e-3, "ミリ秒"), (1e-6, "マイクロ秒"), (1e-9, "ナノ秒")):
        if s >= u: return "%s %s" % (n(s/u), k)
    return "1 ナノ秒より短い"

def element_table():
    # The confirmed isotopes, where the longest-lived of the table is not yet confirmed.
    best = longest() | {112: (30, 173), 114: (2, 175), 118: (7e-4, 176)}; rows = []
    for r in elements():
        z = int(r[0]); w = r[4] or "\\[%d\\]" % (z + best[z][1])
        ie = "%.2f" % float(r[8]) if r[8] else ""
        rows.append("| %d | %s | %s | %s | %s | %s | %s |" % (z, r[1], r[2], w, config(r[6]), ie, r[11] if len(r) > 11 else ""))
    out = opener("付録A　元素の表", "app-elements", "118 の元素を、番号の順に並べた。\n値の無い欄は、測られていないか、決められていないものである。")
    out += """原子量は、国際純正応用化学連合の委員会（CIAAW）が 2024 年に示した簡略値である。
角括弧の数は、天然に決まった混ざりかたが無い元素で、もっとも長生きの同位体の質量数を示す。
イオン化エネルギーは一つめの電子のもので、米国標準技術研究所（NIST）の値を小数第二位に丸めた。
104 番より先の電子配置とイオン化エネルギーは、計算や見積もりによる。
プラセオジム、プロトアクチニウム、フェルミウム、メンデレビウムのイオン化エネルギーも、測定から推し量った値である。
確認の済んでいない同位体は、質量数の欄から除いた。
電気陰性度は Pauling の尺度による。

"""
    cuts = [0, 21, 47, 73, 98, 118]
    for i, j in zip(cuts, cuts[1:]):
        if i: out += "@page-break\n\n"
        out += "@column-widths 2.5zw 2.5zw 8.5zw 5zw 9.8zw 3.2zw 3zw\n| 番号 | 記号 | 名前 | 原子量 | 電子配置 | eV | 陰性度 |\n|---:|---|---|---:|---|---:|---:|\n" + "\n".join(rows[i:j]) + "\n\n"
    return out

ORB = [("1s", 1, 0, 6), ("2s", 2, 0, 14), ("2p", 2, 1, 14), ("3s", 3, 0, 26), ("3p", 3, 1, 26), ("3d", 3, 2, 26), ("3dxz", 3, 2, 26), ("4s", 4, 0, 42), ("4p", 4, 1, 42), ("4d", 4, 2, 42), ("4f", 4, 3, 42)]
TEXT = {
 "1s": "いちばん低い段。\n節が無く、中心にいちばん濃い。\n水素の原子も、ヘリウムの原子も、電子はここにいる。",
 "2s": "丸い殻が一つ、内側の芯を包んでいる。\nあいだの白い輪が節である。\n芯のぶんだけ核に近づけるので、電子の多い原子では 2p より低くなる。",
 "2p": "上下に分かれた二つの塊。\nあいだの水平な面が節になる。\n向きの違う仲間が三つあり、炭素や酸素の腕の向きを決める材料になった。",
 "3s": "殻が二重になった。\nナトリウムの外側の一個は、この雲にいる。\n広がりが大きく、手放しやすい。",
 "3p": "二つの塊の内側に、もう一組の小さな塊が見える。\n塩素の外側の五個が、この形の三つの向きに分かれて入る。",
 "3d": "上下の塊と、腰のまわりの輪。\n輪の断面が、左右の二つの塊に見えている。\n節は二枚の円錐の面になる。",
 "3dxz": "同じ 3d の、別の向き。\n四つ葉のように分かれ、節は縦と横の二枚の面である。\n鉄や銅の色は、この仲間のあいだを電子が移ることから生まれる。",
 "4s": "殻が三重になった。\nカリウムとカルシウムでは、3d より先にここへ電子が入る。\n芯が核の近くまで届いているからである。",
 "4p": "2p の形を、二度くり返した入れ子になっている。\n臭素の外側の電子が入る。",
 "4d": "3d の形の内側に、もう一組。\n銀やパラジウムの電子が、ここを埋めていく。",
 "4f": "上下に六つの塊が並ぶ。\n節は三枚になる。\n広がりのわりに外へ届かず、隣の原子と手をつなぎにくいので、ランタノイドの元素は性質がよく似る。",
}

def radial(n, l):
    a = 2.0/n
    def f(r):
        rho = a*r; k = n - l - 1; al = 2*l + 1
        L = sum((-1)**i*math.comb(k + al, k - i)*rho**i/math.factorial(i) for i in range(k + 1))
        return (rho**l*math.exp(-rho/2)*L*r)**2
    return f

def orbital_atlas():
    out = opener("付録B　軌道の図鑑", "app-orbitals", "水素の電子が取りうる雲を、1s から 4f まで並べた。\n点は、方程式の解から計算した確率に比例して打っている。")
    for i, (name, n, l, half) in enumerate(ORB):
        label = {"3dxz": "3d（四つ葉の向き）", "3d": "3d（縦の向き）"}.get(name, name)
        f = radial(n, l); R = half*1.4 if n == 1 else half
        xs = [R*j/160 for j in range(161)]; top = max(f(x) for x in xs)
        X = lambda r: 10.5*r/R
        step = {1: 2, 2: 4, 3: 5, 4: 10}[n]
        fig = [r"\draw[->] (0,0) -- (0,2.7);", r"\draw[->] (0,0) -- (11,0);", r"\node[anchor=west] at (0.15,2.75) {見つかりやすさ};"]
        fig += [r"\draw (%.2f,0) -- (%.2f,-0.1);" % (X(t), X(t)) + "\n" + r"\node[below] at (%.2f,-0.1) {%d};" % (X(t), t) for t in range(0, int(R) + 1, step)]
        fig.append(poly([(X(x), 2.2*f(x)/top) for x in xs], "ai,very thick"))
        mean = (3*n*n - l*(l + 1))/2
        out += "@label sec-orbital-%s\n@nonumber\n@notoc\n## %s\n\n@clouds.cloud %s %d 6000\n\n@nonumber\n@math\n```tikz width=84mm alt=\"%s の電子が、中心から測った距離ごとにどれだけ見つかりやすいかを表す曲線。\"\n%s\n```\n\n%s\n\n" % (name, label, name, half, name, "\n".join(fig), TEXT[name])
        out += "| 段の高さ | 節の数 | 中心からの平均の距離 | 図の一辺 |\n|---|---|---|---|\n| −%.2f eV | %d | ボーア半径の %g 倍 | ボーア半径の %d 倍 |\n\n" % (13.6057/n**2, n - 1, mean, 2*half)
        if i < len(ORB) - 1: out += "@page-break\n\n"
    return out

def zoom(z0, z1, n0, n1):
    N = nuclides(); w, h = 0.80, 0.62; out = []
    X = lambda n: 1.0 + w*(n - n0); Y = lambda z: h*(z - z0)
    for z in range(z0, z1 + 1):
        ns = [n for n in range(n0, n1 + 1) if (z, n) in N and N[z, n]["obs"]]
        if not ns: continue
        for n in ns:
            t = seconds(N[z, n]["hl"])
            c = "ai-mid" if t == math.inf else "ai-light" if t > 1e6*YEAR else "ai-pale" if t > 86400 else "paper" if t > 1 else "ink-pale"
            out += [r"\filldraw[fill=%s,draw=ink-mid] (%.2f,%.2f) rectangle (%.2f,%.2f);" % (c, X(n), Y(z), X(n) + w, Y(z) + h), r"\node at (%.2f,%.2f) {%d};" % (X(n) + w/2, Y(z) + h/2, z + n)]
        out.append(r"\node[anchor=east] at (%.2f,%.2f) {%s};" % (X(ns[0]) - .06, Y(z) + h/2, SYM.get(z, "n")))
    for n in range(n0, n1 + 1): out.append(r"\node at (%.2f,-0.35) {%d};" % (X(n) + w/2, n))
    out.append(r"\node[anchor=east] at (%.2f,-1.0) {中性子の数};" % (X(n1 + 1)))
    for m in (2, 8, 20, 28, 50, 82, 126, 184):
        if n0 < m <= n1: out.append(r"\draw[ink,thick,dashed] (%.2f,0) -- (%.2f,%.2f);" % (X(m + 1), X(m + 1), Y(z1 + 1)))
    return out

def chart_atlas():
    out = opener("付録C　核図表の拡大", "app-chart", "図 [ref-number fig-chart] の両端を、升目の中の質量数が読める大きさにした。")
    out += "升目の数は質量数、左の記号は元素である。\n濃い藍は崩壊の見えていないもの、中くらいの藍は半減期が百万年より長いもの、淡い藍は一日より長いもの、白は一秒より長いもの、灰色はそれより短いものを示す。\n破線は、中性子の魔法数の右端に引いた。\n値は NUBASE2020 による。\n\n"
    for i, (t, a) in enumerate([("水素から硫黄まで", (1, 16, 0, 13)), ("炭素からニッケルまで", (6, 28, 14, 27)), ("塩素からジルコニウムまで", (17, 40, 28, 41)), ("ラザホージウムからダームスタチウムまで", (104, 112, 149, 162)), ("ハッシウムからオガネソンまで", (104, 118, 163, 176))]):
        if i in (1, 2, 3): out += "@page-break\n\n"
        out += "@nonumber\n## %s\n\n@nonumber\n@math\n```tikz width=%dmm alt=\"%sの核図表。升目に質量数が書いてある。\"\n%s\n```\n\n" % (t, 92 if "塩素" in t else 112, t, "\n".join(zoom(*a)))
    return out

MODE = {"beta-": "β崩壊", "beta+/EC": "β崩壊、電子捕獲", "alpha": "α崩壊", "SF": "自発核分裂", "stable": "", "2beta-": "二重のβ崩壊"}
LIST = [(0,1),(1,0),(1,1),(1,2),(2,1),(2,2),(4,3),(6,6),(6,7),(6,8),(7,7),(8,8),(8,16),(12,20),(20,20),(20,28),(26,30),(26,32),(28,28),(28,34),(28,50),(43,55),(50,82),(52,76),(55,82),(56,81),(82,124),(82,126),(83,126),(84,128),(86,136),(88,138),(90,142),(92,143),(92,146),(93,146),(94,145),(94,150),(98,151),(100,158),(105,163),(112,165),(112,173),(114,172),(115,173),(116,177),(117,177),(118,176)]

def nuclide_table():
    N = nuclides(); out = "@page-break\n\n@nonumber\n## この本に出てくる核種\n\n結合エネルギーは核子一つあたりの測定値（AME2020）、半減期と崩壊の道は NUBASE2020 による。\n空いた欄は、測定値が無いか、崩壊が見えていないものである。\n\n"
    rows = []
    for z, n in LIST:
        r = N[z, n]
        rows.append("| %s | %d | %d | %s | %s | %s |" % ("中性子" if z == 0 else "%s %d" % (JA[SYM[z]], z + n), z, n, "%.4f" % (r["b"]/1000) if r["b"] and z + n > 1 else "", duration(seconds(r["hl"])), MODE.get(r["mode"], r["mode"])))
    cuts = [0, 21, len(rows)]
    for i, j in zip(cuts, cuts[1:]):
        if i: out += "@page-break\n\n"
        out += "@column-widths 9zw 3zw 4zw 5zw 7zw 8zw\n| 核種 | 陽子 | 中性子 | MeV | 半減期 | 崩壊の道 |\n|---|---:|---:|---:|---|---|\n" + "\n".join(rows[i:j]) + "\n\n"
    return out

w = lambda f, s: open("appendices/" + f, "w", encoding="utf-8").write(s.rstrip("\n") + "\n")
w("a-elements.gm", element_table())
w("b-orbitals.gm", "@import functions/clouds.emet * as clouds\n\n" + orbital_atlas())
w("c-chart.gm", chart_atlas() + nuclide_table())
