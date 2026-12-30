import sys
from collections import Counter
for n in('manual','kanikosen','logic'):
    c=Counter()
    for l in open(f'counts-{n}.tsv'):
        p=l.rstrip('\n').split('\t')
        if p[0]=='page' and p[1]=='origin':c[(p[2],p[3],p[4])]+=int(p[5])
        elif p[0]=='page' and p[1]=='figure origin':c[('TikZ図の字','',p[2])]+=int(p[3])
    t=sum(c.values());g=Counter()
    for (k,q,o),v in c.items(): g[('原稿' if o=='source' else '不明' if o=='unknown' else '生成 ')+('' if o in('source','unknown') else k+' '+o[5:])]+=v
    s=sum(v for k,v in g.items() if k.startswith('生成'))
    print(n,t,'生成計',s,f"{100*s/t:.1f}%")
    for k,v in g.most_common():print('  ',k,v,f'{100*v/t:.2f}%')
