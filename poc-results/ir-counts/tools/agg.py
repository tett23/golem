import sys
from collections import defaultdict,OrderedDict
rounds=[];book={};page=defaultdict(int);np=0;cur=None
for l in open(sys.argv[1]):
    g,*k,v=l.rstrip('\n').split('\t');k='|'.join(k);v=int(v)
    if g=='book':book[k]=v
    elif g=='page':page[k]+=v;np+=(k=='pdUses')
    elif g.startswith('round'):
        if cur is None:cur=OrderedDict()
        if g=='round.end':rounds.append(cur);cur=None
        else:cur[g+' '+k]=v
print('book',sorted(book.items(),key=lambda x:-x[1])[:45])
keys=list(OrderedDict((k,1) for r in rounds for k in r))
for k in keys:print(k,*[r.get(k,'-') for r in rounds],sep='\t')
print('pages',np)
for k,v in sorted(page.items(),key=lambda x:-x[1]):print(' ',k,v)
